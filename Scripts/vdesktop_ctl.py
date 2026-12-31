#!/usr/bin/env python3
"""Isolated Virtual macOS Desktop Controller for Safarium Dual-State QA.

Controls the background macOS graphical user session (`safaritest`, non-console
Aqua session via documented Screen Sharing / RFB Apple-DH authentication) so
native Safari.app and /Applications/Safarium.app can both be genuinely activated
and deactivated (real macOS active/inactive traffic lights, Liquid Glass, focus
rings, selection states) with ZERO interference to `milo`'s physical displays.

Credentials are read strictly at runtime from 0600 `/tmp/safaritest_creds`.
"""

from __future__ import annotations

import argparse
import ctypes
import datetime
import hashlib
import json
import os
import plistlib
import pwd
import signal
import socket
import struct
import subprocess
import sys
import time
import urllib.parse
import uuid
from pathlib import Path

VUSER = "safaritest"
CREDS_PATH = "/tmp/safaritest_creds"
HELPER_SRC = "/tmp/vdesktop_ax_helper.swift"
HELPER_BIN = "/tmp/vdesktop_ax_helper"
MILO_UID = 501

SWIFT_HELPER_SOURCE = r'''
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

func axAttr(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
}

func jsonOut(_ obj: Any) {
    if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
       let s = String(data: data, encoding: .utf8) {
        print(s)
    }
}

func matchApp(_ query: String) -> NSRunningApplication? {
    let q = query.lowercased()
    let apps = NSWorkspace.shared.runningApplications
    // Exact bundle ID or localized name
    for a in apps {
        if let bid = a.bundleIdentifier?.lowercased(), bid == q { return a }
        if let name = a.localizedName?.lowercased(), name == q { return a }
    }
    // Common aliases
    let aliasMap: [String: String] = [
        "safari": "com.apple.safari",
        "safarium": "com.milo.safarium",
        "finder": "com.apple.finder",
    ]
    if let targetBid = aliasMap[q] {
        for a in apps {
            if a.bundleIdentifier?.lowercased() == targetBid { return a }
        }
    }
    // Substring match
    for a in apps where a.activationPolicy == .regular {
        if let name = a.localizedName?.lowercased(), name.contains(q) { return a }
        if let bid = a.bundleIdentifier?.lowercased(), bid.contains(q) { return a }
        if let exe = a.executableURL?.lastPathComponent.lowercased(), exe.contains(q) { return a }
    }
    return nil
}

func listWindows(appFilter: String?) -> [[String: Any]] {
    let activePid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
    var targetPid: pid_t? = nil
    if let f = appFilter, !f.isEmpty {
        targetPid = matchApp(f)?.processIdentifier
    }
    guard let wins = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return []
    }
    var out: [[String: Any]] = []
    for w in wins {
        let layer = w[kCGWindowLayer as String] as? Int ?? -1
        if layer != 0 { continue }
        let pid = w[kCGWindowOwnerPID as String] as? Int ?? 0
        if let tp = targetPid, pid != Int(tp) { continue }
        let owner = w[kCGWindowOwnerName as String] as? String ?? ""
        if let f = appFilter, !f.isEmpty, targetPid == nil {
            if !owner.lowercased().contains(f.lowercased()) { continue }
        }
        let wid = w[kCGWindowNumber as String] as? Int ?? 0
        let title = w[kCGWindowName as String] as? String ?? ""
        let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        out.append([
            "wid": wid,
            "pid": pid,
            "owner": owner,
            "title": title,
            "active": pid == Int(activePid),
            "bounds": [
                "x": b["X"] ?? 0,
                "y": b["Y"] ?? 0,
                "width": b["Width"] ?? 0,
                "height": b["Height"] ?? 0,
            ],
        ])
    }
    return out
}

func findAXWindow(app: NSRunningApplication, titleSubstr: String?, targetWid: Int? = nil) -> AXUIElement? {
    let appEl = AXUIElementCreateApplication(app.processIdentifier)
    guard let wins = axAttr(appEl, kAXWindowsAttribute) as? [AXUIElement], !wins.isEmpty else {
        return nil
    }
    if let tw = targetWid, tw > 0 {
        // Match by bounds/title from CGWindowList
        if let cgWins = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
           let cgMatch = cgWins.first(where: { ($0[kCGWindowNumber as String] as? Int ?? 0) == tw }) {
            let cgTitle = cgMatch[kCGWindowName as String] as? String ?? ""
            let cgBounds = cgMatch[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let cgW = cgBounds["Width"] as? Double ?? -1
            let cgH = cgBounds["Height"] as? Double ?? -1
            for w in wins {
                var sizeVal: CFTypeRef?
                var sz = CGSize.zero
                if AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &sizeVal) == .success, let sv = sizeVal {
                    AXValueGetValue(sv as! AXValue, .cgSize, &sz)
                }
                let t = axAttr(w, kAXTitleAttribute) as? String ?? ""
                if abs(Double(sz.width) - cgW) <= 2 && abs(Double(sz.height) - cgH) <= 2 && (cgTitle.isEmpty || t == cgTitle) {
                    return w
                }
            }
        }
    }
    if let sub = titleSubstr, !sub.isEmpty {
        let q = sub.lowercased()
        for w in wins {
            let t = (axAttr(w, kAXTitleAttribute) as? String ?? "").lowercased()
            if t.contains(q) { return w }
        }
    }
    // Prefer focused/main window
    if let fw = axAttr(appEl, kAXFocusedWindowAttribute) {
        return (fw as! AXUIElement)
    }
    return wins.first
}

func dumpElement(_ el: AXUIElement, depth: Int, maxDepth: Int, winOrigin: CGPoint, out: inout [[String: Any]]) {
    if depth > maxDepth { return }
    let role = axAttr(el, kAXRoleAttribute) as? String ?? ""
    let subrole = axAttr(el, kAXSubroleAttribute) as? String ?? ""
    let title = axAttr(el, kAXTitleAttribute) as? String ?? ""
    let desc = axAttr(el, kAXDescriptionAttribute) as? String ?? ""
    let val = axAttr(el, kAXValueAttribute) as? String ?? ""
    let ident = axAttr(el, kAXIdentifierAttribute) as? String ?? ""
    if !title.isEmpty || !desc.isEmpty || !ident.isEmpty || role == "AXButton" || role == "AXRadioButton" || role == "AXCheckBox" || role == "AXPopUpButton" || role == "AXTextField" || role == "AXToolbar" || role == "AXTabGroup" {
        var item: [String: Any] = ["depth": depth, "role": role]
        if !subrole.isEmpty { item["subrole"] = subrole }
        if !title.isEmpty { item["title"] = title }
        if !desc.isEmpty { item["desc"] = desc }
        if !ident.isEmpty { item["id"] = ident }
        if !val.isEmpty && val.count < 80 { item["value"] = val }
        var pos = CGPoint.zero
        var sz = CGSize.zero
        var hasPos = false
        var hasSz = false
        if let pv = axAttr(el, kAXPositionAttribute) {
            hasPos = AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
        }
        if let sv = axAttr(el, kAXSizeAttribute) {
            hasSz = AXValueGetValue(sv as! AXValue, .cgSize, &sz)
        }
        if hasPos && hasSz {
            item["frame"] = [
                "x": Double(pos.x),
                "y": Double(pos.y),
                "w": Double(sz.width),
                "h": Double(sz.height),
            ]
            item["win_frame"] = [
                "x": Double(pos.x - winOrigin.x),
                "y": Double(pos.y - winOrigin.y),
                "w": Double(sz.width),
                "h": Double(sz.height),
            ]
        }
        out.append(item)
    }
    if let children = axAttr(el, kAXChildrenAttribute) as? [AXUIElement] {
        for c in children {
            dumpElement(c, depth: depth + 1, maxDepth: maxDepth, winOrigin: winOrigin, out: &out)
        }
    }
}

func findAXMatch(_ el: AXUIElement, query: String, roleFilter: String?, depth: Int, maxDepth: Int) -> AXUIElement? {
    if depth > maxDepth { return nil }
    let role = axAttr(el, kAXRoleAttribute) as? String ?? ""
    let title = axAttr(el, kAXTitleAttribute) as? String ?? ""
    let desc = axAttr(el, kAXDescriptionAttribute) as? String ?? ""
    let ident = axAttr(el, kAXIdentifierAttribute) as? String ?? ""
    let q = query.lowercased()
    let roleOk = (roleFilter == nil || roleFilter!.isEmpty || role.lowercased() == roleFilter!.lowercased())
    if roleOk && (title.lowercased().contains(q) || desc.lowercased().contains(q) || ident.lowercased() == q) {
        return el
    }
    if let children = axAttr(el, kAXChildrenAttribute) as? [AXUIElement] {
        for c in children {
            if let hit = findAXMatch(c, query: query, roleFilter: roleFilter, depth: depth + 1, maxDepth: maxDepth) {
                return hit
            }
        }
    }
    return nil
}

func inspectImage(_ path: String) -> [String: Any] {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        return ["ok": false, "error": "cannot load image"]
    }
    let w = cg.width, h = cg.height
    let rep = NSBitmapImageRep(cgImage: cg)
    var maxRG = -999
    var maxGR = -999
    let yEnd = min(96, h)
    let xEnd = min(190, w)
    for y in min(12, yEnd)..<yEnd {
        for x in min(16, xEnd)..<xEnd {
            if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                let r = Int(c.redComponent * 255)
                let g = Int(c.greenComponent * 255)
                if r - g > maxRG { maxRG = r - g }
                if g - r > maxGR { maxGR = g - r }
            }
        }
    }
    return [
        "ok": true,
        "width_px": w,
        "height_px": h,
        "traffic_light_max_rg": maxRG,
        "traffic_light_max_gr": maxGR,
        "detected_state": maxRG > 60 ? "active" : (maxRG < 15 ? "inactive" : "ambiguous"),
    ]
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else {
    fputs("missing command\n", stderr); exit(2)
}

switch cmd {
case "session":
    let d = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    let front = NSWorkspace.shared.frontmostApplication
    var apps: [[String: Any]] = []
    for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
        apps.append([
            "name": a.localizedName ?? "",
            "bundle": a.bundleIdentifier ?? "",
            "pid": a.processIdentifier,
            "active": a.isActive,
        ])
    }
    jsonOut([
        "uid": d["kCGSSessionUserIDKey"] ?? -1,
        "user": d["kCGSSessionUserNameKey"] ?? "",
        "on_console": (d["kCGSSessionOnConsoleKey"] as? Int ?? 0) == 1,
        "login_done": (d["kCGSessionLoginDoneKey"] as? Int ?? 0) == 1,
        "ax_trusted": AXIsProcessTrusted(),
        "frontmost": front?.localizedName ?? "",
        "frontmost_bundle": front?.bundleIdentifier ?? "",
        "apps": apps,
        "windows": listWindows(appFilter: nil),
    ])

case "windows":
    let appFilter = args.count > 1 ? args[1] : nil
    jsonOut(["windows": listWindows(appFilter: appFilter)])

case "activate":
    guard args.count >= 2, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "app not running"]); exit(1)
    }
    let ok = app.activate()
    let titleSub = args.count >= 3 && !args[2].isEmpty ? args[2] : nil
    let targetWid = args.count >= 4 ? Int(args[3]) : nil
    if titleSub != nil || (targetWid ?? 0) > 0,
       let w = findAXWindow(app: app, titleSubstr: titleSub, targetWid: targetWid) {
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
    usleep(250_000)
    jsonOut(["ok": ok, "pid": app.processIdentifier, "name": app.localizedName ?? "", "active": app.isActive])

case "close-window":
    guard args.count >= 2, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "app not running"]); exit(1)
    }
    let titleSub = args.count >= 3 && !args[2].isEmpty ? args[2] : nil
    guard let w = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no window"]); exit(1)
    }
    if let cb = axAttr(w, kAXCloseButtonAttribute) {
        let err = AXUIElementPerformAction(cb as! AXUIElement, kAXPressAction as CFString)
        jsonOut(["ok": err == .success, "err": err.rawValue])
    } else {
        jsonOut(["ok": false, "error": "no close button"]); exit(1)
    }

case "resize":
    guard args.count >= 6, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: resize <app> <x> <y> <w> <h> [title]"]); exit(1)
    }
    let x = Double(args[2]) ?? 100
    let y = Double(args[3]) ?? 100
    let w = Double(args[4]) ?? 1250
    let h = Double(args[5]) ?? 760
    let titleSub = args.count >= 7 && !args[6].isEmpty ? args[6] : nil
    guard let win = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no AX window found"]); exit(1)
    }
    var pos = CGPoint(x: x, y: y)
    var size = CGSize(width: w, height: h)
    let pVal = AXValueCreate(.cgPoint, &pos)!
    let sVal = AXValueCreate(.cgSize, &size)!
    let e1 = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, pVal)
    let e2 = AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sVal)
    // Apply position again in case clamping shifted it during resize
    let _ = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, pVal)
    usleep(150_000)
    jsonOut(["ok": e1 == .success && e2 == .success, "pos_err": e1.rawValue, "size_err": e2.rawValue, "windows": listWindows(appFilter: args[1])])

case "menu":
    guard args.count >= 4, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: menu <app> <menu> <item> [subitem]"]); exit(1)
    }
    app.activate()
    usleep(150_000)
    let appEl = AXUIElementCreateApplication(app.processIdentifier)
    guard let mb = axAttr(appEl, kAXMenuBarAttribute) else {
        jsonOut(["ok": false, "error": "no menubar"]); exit(1)
    }
    let mbEl = mb as! AXUIElement
    let mQuery = args[2].lowercased()
    let iQuery = args[3].lowercased()
    let sQuery = args.count >= 5 && !args[4].isEmpty ? args[4].lowercased() : nil
    func findChild(_ parent: AXUIElement, _ q: String) -> AXUIElement? {
        guard let kids = axAttr(parent, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for k in kids {
            let t = (axAttr(k, kAXTitleAttribute) as? String ?? "").lowercased()
            if t == q { return k }
        }
        for k in kids {
            let t = (axAttr(k, kAXTitleAttribute) as? String ?? "").lowercased()
            if t.contains(q) { return k }
        }
        return nil
    }
    guard let topItem = findChild(mbEl, mQuery),
          let topMenu = (axAttr(topItem, kAXChildrenAttribute) as? [AXUIElement])?.first,
          let midItem = findChild(topMenu, iQuery) else {
        jsonOut(["ok": false, "error": "menu item not found"]); exit(1)
    }
    var target = midItem
    if let sq = sQuery {
        if let subMenu = (axAttr(midItem, kAXChildrenAttribute) as? [AXUIElement])?.first,
           let leaf = findChild(subMenu, sq) {
            target = leaf
        } else {
            jsonOut(["ok": false, "error": "submenu item not found"]); exit(1)
        }
    }
    let err = AXUIElementPerformAction(target, kAXPressAction as CFString)
    let pressedTitle = axAttr(target, kAXTitleAttribute) as? String ?? ""
    jsonOut(["ok": err == .success, "err": err.rawValue, "pressed": pressedTitle])

case "dump-ax":
    guard args.count >= 2, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "app not running"]); exit(1)
    }
    let titleSub = args.count >= 3 && !args[2].isEmpty ? args[2] : nil
    let maxDepth = args.count >= 4 ? (Int(args[3]) ?? 6) : 6
    guard let win = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no window"]); exit(1)
    }
    var winOrigin = CGPoint.zero
    if let pv = axAttr(win, kAXPositionAttribute) {
        AXValueGetValue(pv as! AXValue, .cgPoint, &winOrigin)
    }
    var winSize = CGSize.zero
    if let sv = axAttr(win, kAXSizeAttribute) {
        AXValueGetValue(sv as! AXValue, .cgSize, &winSize)
    }
    var out: [[String: Any]] = []
    dumpElement(win, depth: 0, maxDepth: maxDepth, winOrigin: winOrigin, out: &out)
    jsonOut([
        "ok": true,
        "window_frame": ["x": Double(winOrigin.x), "y": Double(winOrigin.y), "w": Double(winSize.width), "h": Double(winSize.height)],
        "count": out.count,
        "elements": out,
    ])

case "move-pt":
    guard args.count >= 4, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: move-pt <app> <win_x> <win_y> [titleSub]"]); exit(1)
    }
    let wx = Double(args[2]) ?? 0
    let wy = Double(args[3]) ?? 0
    let titleSub = args.count >= 5 && !args[4].isEmpty ? args[4] : nil
    guard let win = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no window"]); exit(1)
    }
    var winOrigin = CGPoint.zero
    if let pv = axAttr(win, kAXPositionAttribute) {
        AXValueGetValue(pv as! AXValue, .cgPoint, &winOrigin)
    }
    let screenPt = CGPoint(x: winOrigin.x + wx, y: winOrigin.y + wy)
    if !app.isActive {
        app.activate()
        usleep(60_000)
    }
    let src = CGEventSource(stateID: .privateState)
    if let mv = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: screenPt, mouseButton: .left) {
        mv.post(tap: .cgSessionEventTap)
    }
    usleep(30_000)
    jsonOut(["ok": true, "pid": app.processIdentifier, "win_pt": ["x": wx, "y": wy], "screen_pt": ["x": Double(screenPt.x), "y": Double(screenPt.y)]])

case "scroll-pt":
    guard args.count >= 5, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: scroll-pt <app> <win_x> <win_y> <delta_px> [steps] [titleSub]"]); exit(1)
    }
    let wx = Double(args[2]) ?? 0
    let wy = Double(args[3]) ?? 0
    let totalDelta = Int32(args[4]) ?? -200
    let steps = max(1, args.count >= 6 ? (Int(args[5]) ?? 8) : 8)
    let titleSub = args.count >= 7 && !args[6].isEmpty ? args[6] : nil
    guard let win = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no window"]); exit(1)
    }
    var winOrigin = CGPoint.zero
    if let pv = axAttr(win, kAXPositionAttribute) {
        AXValueGetValue(pv as! AXValue, .cgPoint, &winOrigin)
    }
    let screenPt = CGPoint(x: winOrigin.x + wx, y: winOrigin.y + wy)
    if !app.isActive {
        app.activate()
        usleep(60_000)
    }
    let src = CGEventSource(stateID: .privateState)
    if let mv = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: screenPt, mouseButton: .left) {
        mv.post(tap: .cgSessionEventTap)
    }
    usleep(30_000)
    let stepDelta = totalDelta / Int32(steps)
    let rem = totalDelta - stepDelta * Int32(steps)
    for i in 0..<steps {
        let d = stepDelta + (i == 0 ? rem : 0)
        if let ev = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1, wheel1: d, wheel2: 0, wheel3: 0) {
            ev.location = screenPt
            ev.post(tap: .cgSessionEventTap)
        }
        usleep(22_000)
    }
    jsonOut(["ok": true, "pid": app.processIdentifier, "win_pt": ["x": wx, "y": wy], "delta_px": totalDelta, "steps": steps])

case "click-pt":
    guard args.count >= 4, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: click-pt <app> <win_x> <win_y> [titleSub] [clicks]"]); exit(1)
    }
    let wx = Double(args[2]) ?? 0
    let wy = Double(args[3]) ?? 0
    let titleSub = args.count >= 5 && !args[4].isEmpty ? args[4] : nil
    let clickCount = args.count >= 6 ? max(1, Int(args[5]) ?? 1) : 1
    guard let win = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no window"]); exit(1)
    }
    var winOrigin = CGPoint.zero
    if let pv = axAttr(win, kAXPositionAttribute) {
        AXValueGetValue(pv as! AXValue, .cgPoint, &winOrigin)
    }
    let screenPt = CGPoint(x: winOrigin.x + wx, y: winOrigin.y + wy)
    app.activate()
    AXUIElementPerformAction(win, kAXRaiseAction as CFString)
    usleep(80_000)
    let src = CGEventSource(stateID: .privateState)
    if let mv = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: screenPt, mouseButton: .left) {
        mv.post(tap: .cgSessionEventTap)
    }
    usleep(30_000)
    for c in 1...clickCount {
        if let down = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: screenPt, mouseButton: .left),
           let up = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: screenPt, mouseButton: .left) {
            down.setIntegerValueField(.mouseEventClickState, value: Int64(c))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(c))
            down.post(tap: .cgSessionEventTap)
            usleep(45_000)
            up.post(tap: .cgSessionEventTap)
            usleep(45_000)
        }
    }
    jsonOut([
        "ok": true,
        "pid": app.processIdentifier,
        "win_pt": ["x": wx, "y": wy],
        "screen_pt": ["x": Double(screenPt.x), "y": Double(screenPt.y)],
        "clicks": clickCount,
    ])

case "type-ascii":
    guard args.count >= 3, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: type-ascii <app> <text>"]); exit(1)
    }
    let text = args[2]
    let asciiMap: [Character: (CGKeyCode, Bool)] = [
        "a": (0, false), "b": (11, false), "c": (8, false), "d": (2, false), "e": (14, false),
        "f": (3, false), "g": (5, false), "h": (4, false), "i": (34, false), "j": (38, false),
        "k": (40, false), "l": (37, false), "m": (46, false), "n": (45, false), "o": (31, false),
        "p": (35, false), "q": (12, false), "r": (15, false), "s": (1, false), "t": (17, false),
        "u": (32, false), "v": (9, false), "w": (13, false), "x": (7, false), "y": (16, false),
        "z": (6, false),
        "A": (0, true), "B": (11, true), "C": (8, true), "D": (2, true), "E": (14, true),
        "F": (3, true), "G": (5, true), "H": (4, true), "I": (34, true), "J": (38, true),
        "K": (40, true), "L": (37, true), "M": (46, true), "N": (45, true), "O": (31, true),
        "P": (35, true), "Q": (12, true), "R": (15, true), "S": (1, true), "T": (17, true),
        "U": (32, true), "V": (9, true), "W": (13, true), "X": (7, true), "Y": (16, true),
        "Z": (6, true),
        "0": (29, false), "1": (18, false), "2": (19, false), "3": (20, false), "4": (21, false),
        "5": (23, false), "6": (22, false), "7": (26, false), "8": (28, false), "9": (25, false),
        ")": (29, true), "!": (18, true), "@": (19, true), "#": (20, true), "$": (21, true),
        "%": (23, true), "^": (22, true), "&": (26, true), "*": (28, true), "(": (25, true),
        "-": (27, false), "_": (27, true), "=": (24, false), "+": (24, true),
        "[": (33, false), "{": (33, true), "]": (30, false), "}": (30, true),
        "\\": (42, false), "|": (42, true), ";": (41, false), ":": (41, true),
        "'": (39, false), "\"": (39, true), ",": (43, false), "<": (43, true),
        ".": (47, false), ">": (47, true), "/": (44, false), "?": (44, true),
        "`": (50, false), "~": (50, true), " ": (49, false), "\n": (36, false), "\t": (48, false),
    ]
    app.activate()
    usleep(80_000)
    let src = CGEventSource(stateID: .privateState)
    var typed = 0
    for ch in text {
        if let (kc, needShift) = asciiMap[ch],
           let d = CGEvent(keyboardEventSource: src, virtualKey: kc, keyDown: true),
           let u = CGEvent(keyboardEventSource: src, virtualKey: kc, keyDown: false) {
            if needShift {
                d.flags = .maskShift
                u.flags = .maskShift
            }
            d.post(tap: .cgSessionEventTap)
            usleep(12_000)
            u.post(tap: .cgSessionEventTap)
            usleep(12_000)
            typed += 1
        }
    }
    jsonOut(["ok": true, "pid": app.processIdentifier, "mode": "keycodes", "length": typed])

case "click-ax":
    guard args.count >= 3, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: click-ax <app> <query> [titleSub] [role]"]); exit(1)
    }
    let query = args[2]
    let titleSub = args.count >= 4 && !args[3].isEmpty ? args[3] : nil
    let roleFilter = args.count >= 5 && !args[4].isEmpty ? args[4] : nil
    guard let win = findAXWindow(app: app, titleSubstr: titleSub) else {
        jsonOut(["ok": false, "error": "no window"]); exit(1)
    }
    guard let el = findAXMatch(win, query: query, roleFilter: roleFilter, depth: 0, maxDepth: 10) else {
        jsonOut(["ok": false, "error": "element not found"]); exit(1)
    }
    let err = AXUIElementPerformAction(el, kAXPressAction as CFString)
    jsonOut([
        "ok": err == .success,
        "err": err.rawValue,
        "role": axAttr(el, kAXRoleAttribute) as? String ?? "",
        "title": axAttr(el, kAXTitleAttribute) as? String ?? "",
        "desc": axAttr(el, kAXDescriptionAttribute) as? String ?? "",
    ])

case "key":
    guard args.count >= 4, let app = matchApp(args[1]) else {
        jsonOut(["ok": false, "error": "usage: key <app> <keycode> <flags_int>"]); exit(1)
    }
    let keyCode = CGKeyCode(Int(args[2]) ?? 0)
    let flags = CGEventFlags(rawValue: UInt64(args[3]) ?? 0)
    if !app.isActive {
        app.activate()
        usleep(120_000)
    }
    let src = CGEventSource(stateID: .privateState)
    var modKeys: [(CGKeyCode, CGEventFlags)] = []
    if flags.contains(.maskCommand)   { modKeys.append((55, .maskCommand)) }
    if flags.contains(.maskShift)     { modKeys.append((56, .maskShift)) }
    if flags.contains(.maskAlternate) { modKeys.append((58, .maskAlternate)) }
    if flags.contains(.maskControl)   { modKeys.append((59, .maskControl)) }
    var curFlags: CGEventFlags = []
    for (mk, mf) in modKeys {
        curFlags.insert(mf)
        if let fd = CGEvent(keyboardEventSource: src, virtualKey: mk, keyDown: true) {
            fd.type = .flagsChanged
            fd.flags = curFlags
            fd.post(tap: .cgSessionEventTap)
            usleep(25_000)
        }
    }
    if let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
       let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
        down.flags = flags
        up.flags = flags
        down.post(tap: .cgSessionEventTap)
        usleep(35_000)
        up.post(tap: .cgSessionEventTap)
        usleep(25_000)
        for (mk, mf) in modKeys.reversed() {
            curFlags.remove(mf)
            if let fu = CGEvent(keyboardEventSource: src, virtualKey: mk, keyDown: false) {
                fu.type = .flagsChanged
                fu.flags = curFlags
                fu.post(tap: .cgSessionEventTap)
                usleep(15_000)
            }
        }
        jsonOut(["ok": true, "pid": app.processIdentifier, "keycode": keyCode])
    } else {
        jsonOut(["ok": false, "error": "failed to create CGEvent"]); exit(1)
    }

case "notify-theme":
    DistributedNotificationCenter.default().post(
        name: Notification.Name("AppleInterfaceThemeChangedNotification"),
        object: nil
    )
    jsonOut(["ok": true])

case "inspect-png":
    guard args.count >= 2 else { exit(2) }
    jsonOut(inspectImage(args[1]))

default:
    fputs("unknown cmd: \(cmd)\n", stderr); exit(2)
}
'''


def get_vuser_uid() -> int:
    try:
        uid = pwd.getpwnam(VUSER).pw_uid
    except KeyError:
        sys.exit(f"ERROR: user '{VUSER}' does not exist.")
    if uid == MILO_UID:
        sys.exit("FATAL SAFETY GUARD: refusing to target milo (uid 501).")
    return uid


def ensure_helper_built() -> str:
    want_hash = hashlib.sha256(SWIFT_HELPER_SOURCE.encode("utf-8")).hexdigest()[:16]
    stamp_path = f"{HELPER_BIN}.sha"
    if os.path.exists(HELPER_BIN) and os.path.exists(stamp_path):
        if Path(stamp_path).read_text().strip() == want_hash:
            return HELPER_BIN
    Path(HELPER_SRC).write_text(SWIFT_HELPER_SOURCE)
    subprocess.run(
        ["swiftc", "-O", HELPER_SRC, "-o", HELPER_BIN],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    os.chmod(HELPER_BIN, 0o755)
    Path(stamp_path).write_text(want_hash)
    return HELPER_BIN


def run_helper_in_vdesktop(*helper_args: str, as_root: bool = True) -> dict:
    uid = get_vuser_uid()
    helper = ensure_helper_built()
    if as_root:
        cmd = ["sudo", "-n", "launchctl", "asuser", str(uid), helper, *helper_args]
    else:
        cmd = ["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER, helper, *helper_args]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"helper failed ({res.returncode}): {res.stdout.strip()} {res.stderr.strip()}")
    return json.loads(res.stdout.strip())


def run_helper_local(*helper_args: str) -> dict:
    helper = ensure_helper_built()
    res = subprocess.run([helper, *helper_args], capture_output=True, text=True, check=True)
    return json.loads(res.stdout.strip())


def check_milo_untouched() -> bool:
    info = run_helper_local("session")
    return bool(info.get("on_console")) and int(info.get("uid", -1)) == MILO_UID


def vdesktop_session_live() -> bool:
    uid = get_vuser_uid()
    r = subprocess.run(["sudo", "-n", "launchctl", "print", f"gui/{uid}"], capture_output=True, text=True)
    if r.returncode != 0:
        return False
    try:
        info = run_helper_in_vdesktop("session")
        return bool(info.get("login_done")) and not bool(info.get("on_console"))
    except Exception:
        return False


def rfb_wake_session() -> None:
    """Connect locally to 127.0.0.1:5900 via Apple DH (type 30) as safaritest to spin up gui/<uid>."""
    if not os.path.exists(CREDS_PATH):
        sys.exit(f"ERROR: credentials file {CREDS_PATH} missing.")
    creds = {}
    with open(CREDS_PATH) as f:
        for line in f:
            if "=" in line:
                k, v = line.strip().split("=", 1)
                creds[k] = v
    user = creds["USERNAME"].encode("utf-8")
    pw = creds["PASSWORD"].encode("utf-8")

    cc = ctypes.CDLL("/usr/lib/system/libcommonCrypto.dylib")

    def aes128_ecb_encrypt(key: bytes, data: bytes) -> bytes:
        out = ctypes.create_string_buffer(len(data) + 16)
        moved = ctypes.c_size_t(0)
        status = cc.CCCrypt(0, 0, 0x0002, key, len(key), None, data, len(data), out, len(out), ctypes.byref(moved))
        if status != 0:
            raise RuntimeError(f"CCCrypt failed: {status}")
        return out.raw[: moved.value]

    def recvall(sock: socket.socket, n: int) -> bytes:
        buf = bytearray()
        while len(buf) < n:
            chunk = sock.recv(n - len(buf))
            if not chunk:
                raise EOFError(f"EOF after {len(buf)}/{n}")
            buf.extend(chunk)
        return bytes(buf)

    s = socket.create_connection(("127.0.0.1", 5900), timeout=15)
    try:
        recvall(s, 12)
        s.sendall(b"RFB 003.008\n")
        num = recvall(s, 1)[0]
        types = list(recvall(s, num))
        if 30 not in types:
            raise RuntimeError(f"RFB security type 30 unavailable: {types}")
        s.sendall(bytes([30]))
        gen, key_len = struct.unpack(">HH", recvall(s, 4))
        prime = int.from_bytes(recvall(s, key_len), "big")
        server_pub = int.from_bytes(recvall(s, key_len), "big")
        priv = int.from_bytes(os.urandom(key_len), "big") % (prime - 2) + 1
        client_pub = pow(gen, priv, prime)
        shared = pow(server_pub, priv, prime)
        aes_key = hashlib.md5(shared.to_bytes(key_len, "big")).digest()
        payload = user[:63].ljust(64, b"\x00") + pw[:63].ljust(64, b"\x00")
        s.sendall(aes128_ecb_encrypt(aes_key, payload) + client_pub.to_bytes(key_len, "big"))
        sec_res = struct.unpack(">I", recvall(s, 4))[0]
        if sec_res != 0:
            raise RuntimeError(f"RFB Apple-DH auth failed: {sec_res}")
        s.sendall(b"\x01")
        hdr = recvall(s, 24)
        name_len = struct.unpack(">I", hdr[20:24])[0]
        recvall(s, name_len)
        s.sendall(struct.pack(">B3xBBBBHHHBBB3x", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0))
        # Wait for Dock & Finder to come online in safaritest
        for _ in range(25):
            if vdesktop_session_live():
                out = subprocess.check_output(["ps", "-u", VUSER, "-o", "comm="], text=True)
                if "Dock" in out and "Finder" in out:
                    break
            time.sleep(0.5)
    finally:
        s.close()

    # Dismiss any auto-launched UURemote strictly inside safaritest (never milo!)
    subprocess.run(["sudo", "-n", "pkill", "-u", VUSER, "-f", "UURemote"], stderr=subprocess.DEVNULL)


def resolve_app_open_target(app: str) -> str:
    low = app.lower()
    if low == "safarium":
        return "/Applications/Safarium.app"
    if low == "safari":
        return "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app" if os.path.exists("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app") else "Safari"
    return app


def resolve_app_query(app: str) -> str:
    base = os.path.basename(app)
    if base.endswith(".app"):
        base = base[:-4]
    return base


def capture_window(out_path: str, app: str | None, wid: int | None, title_sub: str | None, state: str, full_screen: bool, include_shadow: bool) -> dict:
    uid = get_vuser_uid()
    app_q = resolve_app_query(app) if app else None

    target_wid = wid
    if not full_screen and target_wid is None:
        if not app_q:
            raise RuntimeError("capture requires --app, --wid, or --full-screen")
        wins = run_helper_in_vdesktop("windows", app_q)["windows"]
        if title_sub:
            matched = [w for w in wins if title_sub.lower() in w.get("title", "").lower()]
            if matched:
                wins = matched
        if not wins:
            raise RuntimeError(f"no on-screen window found for app '{app}' in {VUSER}")
        target_wid = int(wins[0]["wid"])

    if state == "active" and app_q:
        run_helper_in_vdesktop("activate", app_q, title_sub or "", str(target_wid or 0))
        time.sleep(0.35)
    elif state == "inactive":
        run_helper_in_vdesktop("activate", "Finder", "", "0")
        time.sleep(0.35)

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sc_cmd = ["sudo", "-n", "launchctl", "asuser", str(uid), "screencapture", "-x"]
    if not include_shadow:
        sc_cmd.append("-o")
    if not full_screen:
        sc_cmd.extend(["-l", str(target_wid)])
    sc_cmd.append(out_path)
    subprocess.run(sc_cmd, check=True)
    subprocess.run(["sudo", "-n", "chown", f"{os.getuid()}:staff", out_path], check=True)

    metrics = run_helper_local("inspect-png", out_path)
    metrics["path"] = os.path.abspath(out_path)
    metrics["wid"] = target_wid
    metrics["requested_state"] = state
    return metrics


KEYCODES = {
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
    "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
    "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
    "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36,
    "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45,
    "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "escape": 53,
    "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126,
}


def main() -> None:
    p = argparse.ArgumentParser(description="Isolated Virtual macOS Desktop Controller (safaritest)")
    sub = p.add_subparsers(dest="cmd", required=True)

    sub.add_parser("status", help="Inspect milo console safety & safaritest virtual desktop state")
    sub.add_parser("ensure", help="Ensure safaritest virtual desktop session is live")

    lp = sub.add_parser("launch", help="Launch app inside safaritest virtual desktop")
    lp.add_argument("app", help="App name or path (e.g. Safari, Safarium, /Applications/Safarium.app)")
    lp.add_argument("--url", default=None, help="Optional URL to open")
    lp.add_argument("--width", type=int, default=None, help="Resize window width in logical pt")
    lp.add_argument("--height", type=int, default=None, help="Resize window height in logical pt")
    lp.add_argument("--x", type=int, default=100, help="Window X position in logical pt")
    lp.add_argument("--y", type=int, default=100, help="Window Y position in logical pt")
    lp.add_argument("--env", action="append", default=[], help="KEY=VAL env var passed to app")
    lp.add_argument("--fresh", action="store_true", help="Quit existing instance in safaritest first")
    lp.add_argument("--wait", type=float, default=3.0, help="Seconds to wait for window")

    wp = sub.add_parser("windows", help="List layer-0 windows inside safaritest")
    wp.add_argument("--app", default=None)

    rp = sub.add_parser("resize", help="Resize/position app window inside safaritest")
    rp.add_argument("app")
    rp.add_argument("width", type=int)
    rp.add_argument("height", type=int)
    rp.add_argument("--x", type=int, default=100)
    rp.add_argument("--y", type=int, default=100)
    rp.add_argument("--title", default="")

    fp = sub.add_parser("focus", help="Genuinely activate app inside safaritest")
    fp.add_argument("app")
    fp.add_argument("--title", default="")

    sub.add_parser("unfocus", help="Activate Finder inside safaritest so target app becomes genuinely INACTIVE")

    ap = sub.add_parser("appearance", help="Switch Light/Dark mode strictly inside safaritest")
    ap.add_argument("mode", choices=["light", "dark"])

    mp = sub.add_parser("menu", help="Press a menu bar item via AXMenuBar inside safaritest")
    mp.add_argument("app")
    mp.add_argument("menu")
    mp.add_argument("item")
    mp.add_argument("subitem", nargs="?", default="")

    dp = sub.add_parser("dump-ax", help="Dump AXUIElement tree of an app window inside safaritest")
    dp.add_argument("app")
    dp.add_argument("--title", default="")
    dp.add_argument("--depth", type=int, default=6)

    ckp = sub.add_parser("click-ax", help="Press an AXUIElement matching query inside safaritest")
    ckp.add_argument("app")
    ckp.add_argument("query")
    ckp.add_argument("--title", default="")
    ckp.add_argument("--role", default="")

    cptp = sub.add_parser("click-pt", help="Click window-relative (win_x, win_y) via cgSessionEventTap inside safaritest (zero HID impact on milo)")
    cptp.add_argument("app")
    cptp.add_argument("win_x", type=float)
    cptp.add_argument("win_y", type=float)
    cptp.add_argument("--title", default="")
    cptp.add_argument("--clicks", type=int, default=1)

    mptp = sub.add_parser("move-pt", help="Move/hover mouse at window-relative (win_x, win_y) inside safaritest (zero HID impact on milo)")
    mptp.add_argument("app")
    mptp.add_argument("win_x", type=float)
    mptp.add_argument("win_y", type=float)
    mptp.add_argument("--title", default="")

    sptp = sub.add_parser("scroll-pt", help="Pixel-scroll at window-relative (win_x, win_y) inside safaritest (negative delta scrolls down; zero HID impact on milo)")
    sptp.add_argument("app")
    sptp.add_argument("win_x", type=float)
    sptp.add_argument("win_y", type=float)
    sptp.add_argument("delta_px", type=int, help="Scroll delta in pixels (negative = scroll down, positive = scroll up)")
    sptp.add_argument("--steps", type=int, default=8)
    sptp.add_argument("--title", default="")

    ttp = sub.add_parser("type-text", help="Type text into focused field inside safaritest (isolated pboard paste by default, or --keycodes for ASCII)")
    ttp.add_argument("app")
    ttp.add_argument("text")
    ttp.add_argument("--keycodes", action="store_true", help="Send raw ANSI keycodes instead of isolated safaritest pboard Cmd+V")

    kp = sub.add_parser("key", help="Send keyboard shortcut via cgSessionEventTap inside safaritest")
    kp.add_argument("app")
    kp.add_argument("keyname")
    kp.add_argument("--cmd", dest="mod_cmd", action="store_true")
    kp.add_argument("--shift", dest="mod_shift", action="store_true")
    kp.add_argument("--opt", dest="mod_opt", action="store_true")
    kp.add_argument("--ctrl", dest="mod_ctrl", action="store_true")

    cp = sub.add_parser("capture", help="Capture 2x Retina PNG of a window or full screen in safaritest")
    cp.add_argument("output")
    cp.add_argument("--app", default=None)
    cp.add_argument("--wid", type=int, default=None)
    cp.add_argument("--title", default=None)
    cp.add_argument("--state", choices=["active", "inactive", "as-is"], default="as-is")
    cp.add_argument("--full-screen", action="store_true")
    cp.add_argument("--shadow", action="store_true")

    cpp = sub.add_parser("capture-pair", help="Capture BOTH genuine ACTIVE and INACTIVE PNGs of a window")
    cpp.add_argument("app")
    cpp.add_argument("active_out")
    cpp.add_argument("inactive_out")
    cpp.add_argument("--wid", type=int, default=None)
    cpp.add_argument("--title", default=None)
    cpp.add_argument("--shadow", action="store_true")

    qp = sub.add_parser("quit", help="Quit app ONLY inside safaritest")
    qp.add_argument("app")

    cwp = sub.add_parser("close-window", help="Close front or title-matching window of app via AXCloseButton")
    cwp.add_argument("app")
    cwp.add_argument("--title", default="")

    runp = sub.add_parser("run", help="Run command inside safaritest Aqua session")
    runp.add_argument("command", nargs=argparse.REMAINDER)

    ssp = sub.add_parser("safari-sync", help="Sync safaritest native Safari Bookmarks/Favorites/ReadingList/Privacy into Safarium for 1:1 overlay parity")
    ssp.add_argument("--plist", default=None, help="Optional explicit Safari Bookmarks.plist path (defaults to safaritest ~/Library/Safari/Bookmarks.plist or BuiltInBookmarks_CN.plist)")

    hp = sub.add_parser("http-server", help="Manage lightweight local HTTP test server (127.0.0.1:18765) for 1:1 Safari vs Safarium testing")
    hp.add_argument("action", choices=["start", "stop", "status"])
    hp.add_argument("--port", type=int, default=18765)

    args = p.parse_args()
    uid = get_vuser_uid()

    if args.cmd == "status":
        milo_ok = check_milo_untouched()
        live = vdesktop_session_live()
        vinfo = run_helper_in_vdesktop("session") if live else None
        print(json.dumps({"milo_on_console": milo_ok, "vdesktop_live": live, "vdesktop": vinfo}, indent=2, ensure_ascii=False))
        return

    if args.cmd == "ensure":
        if not vdesktop_session_live():
            rfb_wake_session()
        milo_ok = check_milo_untouched()
        live = vdesktop_session_live()
        print(json.dumps({"milo_on_console": milo_ok, "vdesktop_live": live}, indent=2))
        if not (milo_ok and live):
            sys.exit(1)
        return

    if not vdesktop_session_live():
        rfb_wake_session()

    if args.cmd == "windows":
        print(json.dumps(run_helper_in_vdesktop("windows", args.app or ""), indent=2, ensure_ascii=False))
    elif args.cmd == "focus":
        print(json.dumps(run_helper_in_vdesktop("activate", resolve_app_query(args.app), args.title), indent=2, ensure_ascii=False))
    elif args.cmd == "unfocus":
        print(json.dumps(run_helper_in_vdesktop("activate", "Finder", ""), indent=2, ensure_ascii=False))
    elif args.cmd == "resize":
        print(json.dumps(run_helper_in_vdesktop("resize", resolve_app_query(args.app), str(args.x), str(args.y), str(args.width), str(args.height), args.title), indent=2, ensure_ascii=False))
    elif args.cmd == "appearance":
        is_dark = args.mode == "dark"
        if is_dark:
            subprocess.run(["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER, "defaults", "write", "-g", "AppleInterfaceStyle", "-string", "Dark"], check=True)
        else:
            subprocess.run(["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER, "defaults", "delete", "-g", "AppleInterfaceStyle"], stderr=subprocess.DEVNULL)
        # Also toggle SkyLight appearance theme inside safaritest so macOS 26 sandboxed apps render genuine Dark/Light mode (zero effect on milo!)
        sl_cmd = (
            "import ctypes; "
            "sl=ctypes.CDLL('/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight'); "
            "sl.SLSSetAppearanceThemeLegacy.argtypes=[ctypes.c_bool]; "
            f"sl.SLSSetAppearanceThemeLegacy({str(is_dark)})"
        )
        subprocess.run(["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER, "python3", "-c", sl_cmd], stderr=subprocess.DEVNULL)
        run_helper_in_vdesktop("notify-theme", as_root=False)
        time.sleep(0.4)
        print(json.dumps({"ok": True, "appearance": args.mode, "milo_on_console": check_milo_untouched()}, indent=2))
    elif args.cmd == "menu":
        print(json.dumps(run_helper_in_vdesktop("menu", resolve_app_query(args.app), args.menu, args.item, args.subitem), indent=2, ensure_ascii=False))
    elif args.cmd == "dump-ax":
        print(json.dumps(run_helper_in_vdesktop("dump-ax", resolve_app_query(args.app), args.title, str(args.depth)), indent=2, ensure_ascii=False))
    elif args.cmd == "click-ax":
        print(json.dumps(run_helper_in_vdesktop("click-ax", resolve_app_query(args.app), args.query, args.title, args.role), indent=2, ensure_ascii=False))
    elif args.cmd == "click-pt":
        print(json.dumps(run_helper_in_vdesktop("click-pt", resolve_app_query(args.app), str(args.win_x), str(args.win_y), args.title, str(args.clicks)), indent=2, ensure_ascii=False))
    elif args.cmd == "move-pt":
        print(json.dumps(run_helper_in_vdesktop("move-pt", resolve_app_query(args.app), str(args.win_x), str(args.win_y), args.title), indent=2, ensure_ascii=False))
    elif args.cmd == "scroll-pt":
        print(json.dumps(run_helper_in_vdesktop("scroll-pt", resolve_app_query(args.app), str(args.win_x), str(args.win_y), str(args.delta_px), str(args.steps), args.title), indent=2, ensure_ascii=False))
    elif args.cmd == "type-text":
        app_q = resolve_app_query(args.app)
        if args.keycodes and all(32 <= ord(c) < 127 or c in "\n\t" for c in args.text):
            print(json.dumps(run_helper_in_vdesktop("type-ascii", app_q, args.text), indent=2, ensure_ascii=False))
        else:
            # Isolated safaritest pboard + Cmd+V via cgSessionEventTap: 100% IME-safe for URLs/ASCII/Chinese, zero impact on milo's clipboard!
            subprocess.run(
                ["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER, "pbcopy"],
                input=args.text.encode("utf-8"),
                check=True,
            )
            time.sleep(0.06)
            res = run_helper_in_vdesktop("key", app_q, str(KEYCODES["v"]), str(0x100000))
            res["mode"] = "isolated-pboard-paste"
            res["length"] = len(args.text)
            print(json.dumps(res, indent=2, ensure_ascii=False))
    elif args.cmd == "key":
        kn = args.keyname.lower()
        if kn not in KEYCODES:
            sys.exit(f"Unknown keyname '{args.keyname}'. Supported: {sorted(KEYCODES)}")
        flags = 0
        if args.mod_shift: flags |= 0x20000
        if args.mod_ctrl:  flags |= 0x40000
        if args.mod_opt:   flags |= 0x80000
        if args.mod_cmd:   flags |= 0x100000
        print(json.dumps(run_helper_in_vdesktop("key", resolve_app_query(args.app), str(KEYCODES[kn]), str(flags)), indent=2))
    elif args.cmd == "quit":
        q = resolve_app_query(args.app)
        subprocess.run(["sudo", "-n", "pkill", "-u", VUSER, "-x", q], stderr=subprocess.DEVNULL)
        time.sleep(0.4)
        print(json.dumps({"ok": True, "quit": q, "user": VUSER}))
    elif args.cmd == "close-window":
        print(json.dumps(run_helper_in_vdesktop("close-window", resolve_app_query(args.app), args.title), indent=2, ensure_ascii=False))
    elif args.cmd == "launch":
        q = resolve_app_query(args.app)
        if args.fresh:
            subprocess.run(["sudo", "-n", "pkill", "-u", VUSER, "-x", q], stderr=subprocess.DEVNULL)
            time.sleep(0.6)
        target = resolve_app_open_target(args.app)
        open_cmd = ["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER]
        if args.env:
            open_cmd.append("env")
            open_cmd.extend(args.env)
        open_cmd.extend(["open", "-a", target])
        if args.url:
            open_cmd.append(args.url)
        subprocess.run(open_cmd, check=True)
        deadline = time.time() + max(args.wait, 1.0)
        wins = []
        while time.time() < deadline:
            wins = run_helper_in_vdesktop("windows", q)["windows"]
            if wins:
                break
            time.sleep(0.25)
        if args.width and args.height and wins:
            run_helper_in_vdesktop("resize", q, str(args.x), str(args.y), str(args.width), str(args.height), "")
            wins = run_helper_in_vdesktop("windows", q)["windows"]
        if wins:
            run_helper_in_vdesktop("activate", q, "")
            time.sleep(0.4)
        print(json.dumps({"ok": bool(wins), "app": q, "windows": wins, "milo_on_console": check_milo_untouched()}, indent=2, ensure_ascii=False))
    elif args.cmd == "capture":
        res = capture_window(args.output, args.app, args.wid, args.title, args.state, args.full_screen, args.shadow)
        print(json.dumps(res, indent=2, ensure_ascii=False))
    elif args.cmd == "capture-pair":
        act = capture_window(args.active_out, args.app, args.wid, args.title, "active", False, args.shadow)
        inact = capture_window(args.inactive_out, args.app, act["wid"], args.title, "inactive", False, args.shadow)
        print(json.dumps({"active": act, "inactive": inact, "milo_on_console": check_milo_untouched()}, indent=2, ensure_ascii=False))
    elif args.cmd == "run":
        cmd = args.command
        if cmd and cmd[0] == "--":
            cmd = cmd[1:]
        if not cmd:
            sys.exit("Usage: vdesktop_ctl.py run -- <cmd> [args...]")
        res = subprocess.run(["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER, *cmd])
        sys.exit(res.returncode)
    elif args.cmd == "safari-sync":
        print(json.dumps(sync_safari_to_safarium(uid, args.plist), indent=2, ensure_ascii=False))
    elif args.cmd == "http-server":
        print(json.dumps(manage_http_server(args.action, args.port), indent=2, ensure_ascii=False))


LOCAL_HTTP_SERVER_SCRIPT = r'''
import http.server
import socketserver
import sys

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18765

PAGES = {
    "/": ("Safarium Test Page", "Safarium Isolated Local Test Page", "Clean deterministic local test page for 1:1 Safari vs Safarium 50% overlay comparison."),
    "/page1": ("Apple — Test", "Apple Local Test Page", "Deterministic tab 1 test content for Compact and Separate tab bar pixel alignment."),
    "/page2": ("GitHub — Test", "GitHub Local Test Page", "Deterministic tab 2 test content for multi-tab alignment and overlay scrollbar testing."),
    "/page3": ("Wikipedia — Test", "Wikipedia Local Test Page", "Deterministic tab 3 test content with predictable layout and zero proxy dependency."),
    "/page4": ("Documentation — Test", "Documentation Local Test Page", "Deterministic tab 4 test content for 4-tab native Safari comparison."),
}

FAVICON_SVG = (
    b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32">'
    b'<rect width="32" height="32" rx="7" fill="#007AFF"/>'
    b'<circle cx="16" cy="16" r="8" fill="#FFFFFF"/>'
    b'</svg>'
)

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/favicon.ico" or path == "/favicon.svg":
            self.send_response(200)
            self.send_header("Content-Type", "image/svg+xml")
            self.send_header("Content-Length", str(len(FAVICON_SVG)))
            self.end_headers()
            self.wfile.write(FAVICON_SVG)
            return

        if path == "/download":
            payload = b"Safarium local QA test download payload\n" * 256
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", 'attachment; filename="safarium-test.bin"')
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return

        if path == "/colored-banner":
            chtml = """<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>Colored Banner — Test</title>
<style>
  html, body { margin: 0; padding: 0; background: #ffffff; font-family: -apple-system, sans-serif; }
  .banner { width: 100%; height: 240px; background: #3B2F20; color: #ffffff; display: flex; align-items: center; padding: 0 36px; box-sizing: border-box; }
  .banner h1 { margin: 0; font-size: 28px; font-weight: 600; }
  .body { padding: 32px 36px; color: #1d1d1f; }
  .box { height: 120px; background: #f5f5f7; border-radius: 12px; margin-bottom: 16px; }
</style>
</head>
<body>
  <div class="banner"><h1>Full-Bleed Dark Banner (#3B2F20)</h1></div>
  <div class="body"><div class="box"></div><div class="box"></div><div class="box"></div></div>
</body>
</html>""".encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(chtml)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(chtml)
            return

        if path == "/video-test":
            vhtml = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>H5 Video Codec Probe</title></head>
<body style="font-family:-apple-system,sans-serif;padding:32px;">
<h1>H5 Video Codec Probe</h1>
<pre id="out">probing...</pre>
<script>
const v = document.createElement('video');
const h264aac = v.canPlayType('video/mp4; codecs="avc1.42E01E, mp4a.40.2"');
const h264high = v.canPlayType('video/mp4; codecs="avc1.640028"');
const mse = (typeof MediaSource !== 'undefined' && MediaSource.isTypeSupported)
  ? MediaSource.isTypeSupported('video/mp4; codecs="avc1.640028"') : false;
const res = { canPlay_avc1_mp4a: h264aac, canPlay_avc1_high: h264high, mse_avc1_high: mse };
document.getElementById('out').textContent = JSON.stringify(res, null, 2);
document.title = 'H5:' + h264aac + '|MSE:' + mse;
</script>
</body></html>""".encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(vhtml)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(vhtml)
            return

        title, heading, subtitle = PAGES.get(path, ("Safarium Test Page", f"Local Path {path}", "Deterministic static page served on 127.0.0.1."))
        # 7 occurrences of "Safarium" for Find-in-Page 1/7 testing + tall body for overlay scrollbar testing
        paragraphs = "".join(
            f'<p class="card">Section {i}: Deterministic content block for 1:1 native Safari vs Safarium pixel comparison.</p>'
            for i in range(1, 32)
        )
        html = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="color-scheme" content="light dark">
<link rel="icon" type="image/svg+xml" href="/favicon.svg">
<title>{title}</title>
<style>
  :root {{ color-scheme: light dark; font-family: -apple-system, BlinkMacSystemFont, sans-serif; }}
  body {{ margin: 0; padding: 40px 56px; background: #ffffff; color: #1d1d1f; line-height: 1.6; }}
  h1 {{ font-size: 28px; font-weight: 600; margin: 0 0 8px; }}
  p.sub {{ color: #6e6e73; margin: 0 0 24px; }}
  .links {{ display: flex; gap: 12px; margin-bottom: 24px; flex-wrap: wrap; }}
  .links a, .links button {{ padding: 6px 14px; border-radius: 8px; border: 1px solid rgba(128,128,128,0.3); background: transparent; color: #007aff; text-decoration: none; font-size: 13px; cursor: pointer; }}
  .card {{ padding: 14px 18px; border-radius: 10px; border: 1px solid #e5e5ea; background: #f5f5f7; margin: 12px 0; }}
  @media (prefers-color-scheme: dark) {{
    body {{ background: #1e1e1e; color: #f5f5f7; }}
    .card {{ background: #2c2c2e; border-color: #3a3a3c; }}
  }}
</style>
</head>
<body>
  <h1>{heading}</h1>
  <p class="sub">{subtitle}</p>
  <div class="links">
    <a href="/page1">Page 1</a>
    <a href="/page2" target="_blank">Open Page 2 (_blank)</a>
    <a href="/page3">Page 3</a>
    <a href="/page4">Page 4</a>
    <a href="/download">Download Test File</a>
    <button onclick="window.open('/page2','popup','width=640,height=480')">window.open()</button>
    <button onclick="alert('Safarium Alert OK')">Alert</button>
    <button onclick="confirm('Safarium Confirm OK')">Confirm</button>
    <button onclick="prompt('Safarium Prompt','ok')">Prompt</button>
  </div>
  <p>Find tokens: Safarium (1) Safarium (2) Safarium (3) Safarium (4) Safarium (5) Safarium (6) Safarium (7)</p>
  {paragraphs}
</body>
</html>
""".encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(html)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(html)

class ReusableTCPServer(socketserver.TCPServer):
    allow_reuse_address = True

with ReusableTCPServer(("127.0.0.1", PORT), Handler) as httpd:
    httpd.serve_forever()
'''


def _pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def manage_http_server(action: str, port: int) -> dict:
    pid_file = f"/tmp/vdesktop_http_{port}.pid"
    script_file = f"/tmp/vdesktop_http_{port}.py"
    log_file = f"/tmp/vdesktop_http_{port}.log"

    existing_pid = None
    if os.path.exists(pid_file):
        try:
            p = int(Path(pid_file).read_text().strip())
            if _pid_alive(p):
                existing_pid = p
        except Exception:
            pass

    urls = [f"http://127.0.0.1:{port}{p}" for p in ("/", "/page1", "/page2", "/page3", "/page4", "/download")]

    if action == "status":
        return {"running": existing_pid is not None, "pid": existing_pid, "port": port, "urls": urls}

    if action == "stop":
        if existing_pid is not None:
            try:
                os.kill(existing_pid, signal.SIGTERM)
                time.sleep(0.2)
            except OSError:
                pass
        for f in (pid_file, script_file, log_file):
            try:
                os.remove(f)
            except FileNotFoundError:
                pass
        return {"ok": True, "stopped_pid": existing_pid, "port": port}

    # start
    if existing_pid is not None:
        return {"ok": True, "already_running": True, "pid": existing_pid, "port": port, "urls": urls}

    Path(script_file).write_text(LOCAL_HTTP_SERVER_SCRIPT)
    with open(log_file, "wb") as lf:
        proc = subprocess.Popen(
            [sys.executable, script_file, str(port)],
            stdin=subprocess.DEVNULL,
            stdout=lf,
            stderr=lf,
            start_new_session=True,
        )
    Path(pid_file).write_text(str(proc.pid))

    # Wait up to 3s for TCP listen
    ready = False
    for _ in range(30):
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                ready = True
                break
        except OSError:
            time.sleep(0.1)
    if not ready:
        raise RuntimeError(f"local HTTP server failed to bind 127.0.0.1:{port}")
    return {"ok": True, "pid": proc.pid, "port": port, "urls": urls}


def sync_safari_to_safarium(uid: int, explicit_plist: str | None) -> dict:
    """Read safaritest Safari Bookmarks.plist (or built-in CN bookmarks) and seed Safarium's Application Support JSONs 1:1."""
    user_plist = f"/Users/{VUSER}/Library/Safari/Bookmarks.plist"
    builtin_cn = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Resources/BuiltInBookmarks_CN.plist"
    builtin_en = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Resources/BuiltInBookmarks_en.plist"

    source_path = explicit_plist
    if not source_path:
        if subprocess.run(["sudo", "-n", "test", "-f", user_plist]).returncode == 0:
            source_path = user_plist
        elif os.path.exists(builtin_cn):
            source_path = builtin_cn
        else:
            source_path = builtin_en

    raw_bytes = subprocess.check_output(["sudo", "-n", "cat", source_path])
    plist_data = plistlib.loads(raw_bytes)
    now_iso = datetime.datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ")

    brand_colors = {
        "apple.com": "#636366",
        "icloud.com": "#3498DB",
        "baidu.com": "#2319DC",
        "sogou.com": "#C23B00",
        "so.com": "#19B955",
        "bing.com": "#636366",
        "baike.baidu.com": "#2319DC",
        "qzone.qq.com": "#2B7DE9",
        "weibo.com": "#636366",
        "linkedin.com": "#636366",
        "dianping.com": "#636366",
        "tripadvisor.cn": "#636366",
        "sina.com.cn": "#636366",
        "youku.com": "#636366",
    }

    def color_for_url(url_str: str) -> str:
        host = urllib.parse.urlparse(url_str).netloc.lower()
        for dom, col in brand_colors.items():
            if host == dom or host.endswith("." + dom):
                return col
        return "#636366"

    def display_domain(url_str: str) -> str:
        host = urllib.parse.urlparse(url_str).netloc.lower()
        return host[4:] if host.startswith("www.") else (host or url_str)

    def convert_children(children: list, is_fav: bool) -> list[dict]:
        items: list[dict] = []
        for ch in children:
            wtype = ch.get("WebBookmarkType", "")
            if wtype == "WebBookmarkTypeLeaf":
                url_str = ch.get("URLString", "")
                if not url_str:
                    continue
                title = (ch.get("URIDictionary") or {}).get("title") or ch.get("Title") or display_domain(url_str)
                items.append({
                    "id": str(uuid.uuid4()).upper(),
                    "title": title,
                    "urlString": url_str,
                    "isFolder": False,
                    "children": [],
                    "iconColorHex": color_for_url(url_str),
                    "isFavorite": is_fav,
                    "createdAt": now_iso,
                })
            elif wtype == "WebBookmarkTypeList":
                sub_title = ch.get("Title", "文件夹")
                if sub_title in ("com.apple.ReadingList", "History"):
                    continue
                sub_items = convert_children(ch.get("Children", []), is_fav=False)
                if sub_items:
                    items.append({
                        "id": str(uuid.uuid4()).upper(),
                        "title": sub_title,
                        "urlString": "",
                        "isFolder": True,
                        "children": sub_items,
                        "isFavorite": False,
                        "createdAt": now_iso,
                    })
        return items

    bookmarks_out: list[dict] = []
    reading_list_out: list[dict] = []
    favorites_count = 0

    for top in plist_data.get("Children", []):
        if top.get("WebBookmarkType") != "WebBookmarkTypeList":
            continue
        tname = top.get("Title", "")
        if tname == "BookmarksBar":
            fav_children = convert_children(top.get("Children", []), is_fav=True)
            favorites_count = len(fav_children)
            bookmarks_out.append({
                "id": str(uuid.uuid4()).upper(),
                "title": "个人收藏",
                "urlString": "",
                "isFolder": True,
                "children": fav_children,
                "isFavorite": False,
                "createdAt": now_iso,
            })
        elif tname == "com.apple.ReadingList":
            for rl in top.get("Children", []):
                url_str = rl.get("URLString", "")
                if not url_str:
                    continue
                title = (rl.get("URIDictionary") or {}).get("title") or display_domain(url_str)
                rl_meta = rl.get("ReadingList") or {}
                summary = rl_meta.get("PreviewText", "")
                reading_list_out.append({
                    "id": str(uuid.uuid4()).upper(),
                    "title": title,
                    "urlString": url_str,
                    "summary": summary,
                    "domain": display_domain(url_str),
                    "isRead": False,
                    "addedAt": now_iso,
                })
        elif tname not in ("History", ""):
            sub_children = convert_children(top.get("Children", []), is_fav=False)
            if sub_children:
                disp = "书签菜单" if tname == "BookmarksMenu" else tname
                bookmarks_out.append({
                    "id": str(uuid.uuid4()).upper(),
                    "title": disp,
                    "urlString": "",
                    "isFolder": True,
                    "children": sub_children,
                    "isFavorite": False,
                    "createdAt": now_iso,
                })

    app_support = f"/Users/{VUSER}/Library/Application Support/Safarium"
    subprocess.run(["sudo", "-n", "-u", VUSER, "mkdir", "-p", app_support], check=True)

    payloads = {
        "bookmarks.json": bookmarks_out,
        "reading_list.json": reading_list_out,
        "tab_groups.json": [],
        "privacy_stats.json": {"totalTrackersBlocked": 0, "blockedByDomain": {}, "recentRecords": []},
    }
    for fname, obj in payloads.items():
        data = (json.dumps(obj, indent=2, ensure_ascii=False, sort_keys=True) + "\n").encode("utf-8")
        dest = os.path.join(app_support, fname)
        subprocess.run(["sudo", "-n", "-u", VUSER, "tee", dest], input=data, stdout=subprocess.DEVNULL, check=True)

    return {
        "ok": True,
        "source_plist": source_path,
        "destination": app_support,
        "favorites_count": favorites_count,
        "bookmark_folders": len(bookmarks_out),
        "reading_list_count": len(reading_list_out),
        "tab_groups_count": 0,
        "privacy_trackers_blocked": 0,
    }


if __name__ == "__main__":
    main()
