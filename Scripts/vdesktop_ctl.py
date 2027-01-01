#!/usr/bin/env python3
"""Isolated Virtual macOS Desktop Controller for Safarium Dual-State QA.

Controls the background macOS graphical user session (`safaritest`) with ZERO
interference to `milo` (uid 501). Credentials read at runtime from 0600 `/tmp/safaritest_creds`.
"""
from __future__ import annotations
import argparse, ctypes, datetime, hashlib, json, os, plistlib, pwd, signal, socket, struct, subprocess, sys, time, urllib.parse, uuid
from pathlib import Path

VUSER = "safaritest"
CREDS_PATH = "/tmp/safaritest_creds"
HELPER_SRC = "/tmp/vdesktop_ax_helper.swift"
HELPER_BIN = "/tmp/vdesktop_ax_helper"
MILO_UID = 501
_HELPER_MTIME_CACHE: dict[str, tuple[int, int, int]] = {}

SWIFT_HELPER_SOURCE = r'''
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

func axAttr(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?; return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
}
func axBatch(_ el: AXUIElement, _ attrs: [String]) -> [String: AnyObject] {
    var vals: CFArray?
    guard AXUIElementCopyMultipleAttributeValues(el, attrs as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &vals) == .success,
          let arr = vals as? [AnyObject], arr.count == attrs.count else { return [:] }
    var out: [String: AnyObject] = [:]; let axType = AXValueGetTypeID()
    for (k, v) in zip(attrs, arr) {
        if CFGetTypeID(v) == axType && AXValueGetType(v as! AXValue) == .axError { continue }
        out[k] = v
    }
    return out
}
func axPoint(_ r: AnyObject?) -> CGPoint? {
    guard let r = r else { return nil }; var pt = CGPoint.zero
    return AXValueGetValue(r as! AXValue, .cgPoint, &pt) ? pt : nil
}
func axSize(_ r: AnyObject?) -> CGSize? {
    guard let r = r else { return nil }; var sz = CGSize.zero
    return AXValueGetValue(r as! AXValue, .cgSize, &sz) ? sz : nil
}
func jsonOut(_ obj: Any) {
    if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
       let s = String(data: data, encoding: .utf8) { print(s) }
}
func matchApp(_ query: String) -> NSRunningApplication? {
    let q = query.lowercased(), apps = NSWorkspace.shared.runningApplications
    for a in apps where a.bundleIdentifier?.lowercased() == q || a.localizedName?.lowercased() == q { return a }
    let aliases = ["safari": "com.apple.safari", "safarium": "com.milo.safarium", "finder": "com.apple.finder"]
    if let bid = aliases[q], let hit = apps.first(where: { $0.bundleIdentifier?.lowercased() == bid }) { return hit }
    return apps.first {
        $0.activationPolicy == .regular && (($0.localizedName?.lowercased().contains(q) ?? false) ||
        ($0.bundleIdentifier?.lowercased().contains(q) ?? false) || ($0.executableURL?.lastPathComponent.lowercased().contains(q) ?? false))
    }
}
func listWindows(appFilter: String?) -> [[String: Any]] {
    let activePid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
    let targetPid: pid_t? = (appFilter?.isEmpty == false) ? matchApp(appFilter!)?.processIdentifier : nil
    guard let wins = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
    var out: [[String: Any]] = []
    for w in wins where (w[kCGWindowLayer as String] as? Int ?? -1) == 0 {
        let pid = w[kCGWindowOwnerPID as String] as? Int ?? 0
        if let tp = targetPid, pid != Int(tp) { continue }
        let owner = w[kCGWindowOwnerName as String] as? String ?? ""
        if let f = appFilter, !f.isEmpty, targetPid == nil, !owner.lowercased().contains(f.lowercased()) { continue }
        let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        out.append(["wid": w[kCGWindowNumber as String] as? Int ?? 0, "pid": pid, "owner": owner,
                    "title": w[kCGWindowName as String] as? String ?? "", "active": pid == Int(activePid),
                    "bounds": ["x": b["X"] ?? 0, "y": b["Y"] ?? 0, "width": b["Width"] ?? 0, "height": b["Height"] ?? 0]])
    }
    return out
}
func findAXWindow(app: NSRunningApplication, titleSubstr: String?, targetWid: Int? = nil) -> AXUIElement? {
    let appEl = AXUIElementCreateApplication(app.processIdentifier)
    guard let wins = axAttr(appEl, kAXWindowsAttribute) as? [AXUIElement], !wins.isEmpty else { return nil }
    if let tw = targetWid, tw > 0,
       let cgAll = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
        let cgPid = cgAll.filter { ($0[kCGWindowLayer as String] as? Int ?? -1) == 0 && ($0[kCGWindowOwnerPID as String] as? Int ?? 0) == Int(app.processIdentifier) }
        if let cgIdx = cgPid.firstIndex(where: { ($0[kCGWindowNumber as String] as? Int ?? 0) == tw }) {
            let cgM = cgPid[cgIdx], cgTitle = cgM[kCGWindowName as String] as? String ?? ""
            let cgB = cgM[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let cgW = cgB["Width"] as? Double ?? -1, cgH = cgB["Height"] as? Double ?? -1
            let eq: (Double, Double, String) -> Bool = { abs($0 - cgW) <= 2 && abs($1 - cgH) <= 2 && (cgTitle.isEmpty || $2 == cgTitle) }
            let ord = cgPid[0..<cgIdx].filter {
                let b = $0[kCGWindowBounds as String] as? [String: Any] ?? [:]
                return eq(b["Width"] as? Double ?? -1, b["Height"] as? Double ?? -1, $0[kCGWindowName as String] as? String ?? "")
            }.count
            let axMatches = wins.filter {
                let m = axBatch($0, [kAXSizeAttribute, kAXTitleAttribute]); let sz = axSize(m[kAXSizeAttribute]) ?? .zero
                return eq(Double(sz.width), Double(sz.height), m[kAXTitleAttribute] as? String ?? "")
            }
            if !axMatches.isEmpty { return axMatches[min(ord, axMatches.count - 1)] }
            if cgIdx < wins.count { return wins[cgIdx] }
        }
    }
    if let sub = titleSubstr, !sub.isEmpty {
        let q = sub.lowercased()
        if let hit = wins.first(where: { (axAttr($0, kAXTitleAttribute) as? String ?? "").lowercased().contains(q) }) { return hit }
    }
    return (axAttr(appEl, kAXFocusedWindowAttribute) as! AXUIElement?) ?? wins.first
}
let dumpAttrs = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                 kAXValueAttribute, kAXIdentifierAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute]
let keepRoles: Set<String> = ["AXButton", "AXRadioButton", "AXCheckBox", "AXPopUpButton", "AXTextField", "AXToolbar", "AXTabGroup"]
func dumpElement(_ el: AXUIElement, depth: Int, maxDepth: Int, winOrigin: CGPoint, out: inout [[String: Any]]) {
    if depth > maxDepth { return }
    let m = axBatch(el, dumpAttrs)
    let role = m[kAXRoleAttribute] as? String ?? "", sub = m[kAXSubroleAttribute] as? String ?? ""
    let title = m[kAXTitleAttribute] as? String ?? "", desc = m[kAXDescriptionAttribute] as? String ?? ""
    let val = m[kAXValueAttribute] as? String ?? "", ident = m[kAXIdentifierAttribute] as? String ?? ""
    if !title.isEmpty || !desc.isEmpty || !ident.isEmpty || keepRoles.contains(role) {
        var item: [String: Any] = ["depth": depth, "role": role]
        if !sub.isEmpty { item["subrole"] = sub }; if !title.isEmpty { item["title"] = title }
        if !desc.isEmpty { item["desc"] = desc }; if !ident.isEmpty { item["id"] = ident }
        if !val.isEmpty && val.count < 80 { item["value"] = val }
        if let pos = axPoint(m[kAXPositionAttribute]), let sz = axSize(m[kAXSizeAttribute]) {
            item["frame"] = ["x": Double(pos.x), "y": Double(pos.y), "w": Double(sz.width), "h": Double(sz.height)]
            item["win_frame"] = ["x": Double(pos.x - winOrigin.x), "y": Double(pos.y - winOrigin.y), "w": Double(sz.width), "h": Double(sz.height)]
        }
        out.append(item)
    }
    if depth < maxDepth, let kids = m[kAXChildrenAttribute] as? [AXUIElement] {
        for c in kids { dumpElement(c, depth: depth + 1, maxDepth: maxDepth, winOrigin: winOrigin, out: &out) }
    }
}
let findAttrs = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute, kAXChildrenAttribute]
func findAXMatch(_ el: AXUIElement, query: String, roleFilter: String?, depth: Int, maxDepth: Int) -> AXUIElement? {
    if depth > maxDepth { return nil }
    let m = axBatch(el, findAttrs)
    let role = m[kAXRoleAttribute] as? String ?? "", title = m[kAXTitleAttribute] as? String ?? ""
    let desc = m[kAXDescriptionAttribute] as? String ?? "", ident = m[kAXIdentifierAttribute] as? String ?? ""
    let q = query.lowercased(), roleOk = roleFilter?.isEmpty ?? true || role.lowercased() == roleFilter!.lowercased()
    if roleOk && (title.lowercased().contains(q) || desc.lowercased().contains(q) || ident.lowercased() == q) { return el }
    if depth < maxDepth, let kids = m[kAXChildrenAttribute] as? [AXUIElement] {
        for c in kids { if let hit = findAXMatch(c, query: query, roleFilter: roleFilter, depth: depth + 1, maxDepth: maxDepth) { return hit } }
    }
    return nil
}
func raiseAndMove(_ app: NSRunningApplication, _ win: AXUIElement, _ wx: Double, _ wy: Double) -> CGPoint {
    let origin = axPoint(axAttr(win, kAXPositionAttribute)) ?? .zero, pt = CGPoint(x: origin.x + wx, y: origin.y + wy)
    app.activate(); AXUIElementPerformAction(win, kAXRaiseAction as CFString); usleep(80_000)
    let src = CGEventSource(stateID: .privateState)
    if let mv = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .left) { mv.post(tap: .cgSessionEventTap) }
    usleep(30_000); return pt
}
func inspectImage(_ path: String) -> [String: Any] {
    guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return ["ok": false, "error": "cannot load image"] }
    let w = cg.width, h = cg.height, rep = NSBitmapImageRep(cgImage: cg); var maxRG = -999, maxGR = -999
    for y in min(12, min(96, h))..<min(96, h) { for x in min(16, min(190, w))..<min(190, w) {
        if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
            let r = Int(c.redComponent * 255), g = Int(c.greenComponent * 255)
            maxRG = max(maxRG, r - g); maxGR = max(maxGR, g - r)
        }
    }}
    return ["ok": true, "width_px": w, "height_px": h, "traffic_light_max_rg": maxRG, "traffic_light_max_gr": maxGR,
            "detected_state": maxRG > 60 ? "active" : (maxRG < 15 ? "inactive" : "ambiguous")]
}
let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { fputs("missing command\n", stderr); exit(2) }
switch cmd {
case "session":
    let d = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:], front = NSWorkspace.shared.frontmostApplication
    let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map {
        ["name": $0.localizedName ?? "", "bundle": $0.bundleIdentifier ?? "", "pid": $0.processIdentifier, "active": $0.isActive] as [String: Any]
    }
    jsonOut(["uid": d["kCGSSessionUserIDKey"] ?? -1, "user": d["kCGSSessionUserNameKey"] ?? "",
             "on_console": (d["kCGSSessionOnConsoleKey"] as? Int ?? 0) == 1, "login_done": (d["kCGSessionLoginDoneKey"] as? Int ?? 0) == 1,
             "ax_trusted": AXIsProcessTrusted(), "frontmost": front?.localizedName ?? "",
             "frontmost_bundle": front?.bundleIdentifier ?? "", "apps": apps, "windows": listWindows(appFilter: nil)])
case "windows":
    jsonOut(["windows": listWindows(appFilter: args.count > 1 ? args[1] : nil)])
case "activate":
    guard args.count >= 2, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "app not running"]); exit(1) }
    let ok = app.activate(), t = args.count >= 3 && !args[2].isEmpty ? args[2] : nil, wid = args.count >= 4 ? Int(args[3]) : nil
    if (t != nil || (wid ?? 0) > 0), let w = findAXWindow(app: app, titleSubstr: t, targetWid: wid) {
        AXUIElementPerformAction(w, kAXRaiseAction as CFString); AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
    usleep(250_000); jsonOut(["ok": ok, "pid": app.processIdentifier, "name": app.localizedName ?? "", "active": app.isActive])
case "close-window":
    guard args.count >= 2, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "app not running"]); exit(1) }
    guard let w = findAXWindow(app: app, titleSubstr: args.count >= 3 && !args[2].isEmpty ? args[2] : nil),
          let cb = axAttr(w, kAXCloseButtonAttribute) else { jsonOut(["ok": false, "error": "no window or close button"]); exit(1) }
    let err = AXUIElementPerformAction(cb as! AXUIElement, kAXPressAction as CFString); jsonOut(["ok": err == .success, "err": err.rawValue])
case "resize":
    guard args.count >= 6, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: resize <app> <x> <y> <w> <h> [title]"]); exit(1) }
    guard let win = findAXWindow(app: app, titleSubstr: args.count >= 7 && !args[6].isEmpty ? args[6] : nil) else { jsonOut(["ok": false, "error": "no AX window found"]); exit(1) }
    var pos = CGPoint(x: Double(args[2]) ?? 100, y: Double(args[3]) ?? 100), size = CGSize(width: Double(args[4]) ?? 1250, height: Double(args[5]) ?? 760)
    let pVal = AXValueCreate(.cgPoint, &pos)!, sVal = AXValueCreate(.cgSize, &size)!
    let e1 = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, pVal), e2 = AXUIElementSetAttributeValue(win, kAXSizeAttribute as CFString, sVal)
    _ = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, pVal); usleep(150_000)
    jsonOut(["ok": e1 == .success && e2 == .success, "pos_err": e1.rawValue, "size_err": e2.rawValue, "windows": listWindows(appFilter: args[1])])
case "menu":
    guard args.count >= 4, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: menu <app> <menu> <item> [subitem]"]); exit(1) }
    app.activate(); usleep(150_000)
    guard let mb = axAttr(AXUIElementCreateApplication(app.processIdentifier), kAXMenuBarAttribute) else { jsonOut(["ok": false, "error": "no menubar"]); exit(1) }
    func findChild(_ p: AXUIElement, _ q: String) -> AXUIElement? {
        guard let kids = axAttr(p, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        let titles = kids.map { (axAttr($0, kAXTitleAttribute) as? String ?? "").lowercased() }
        return titles.firstIndex(of: q).map { kids[$0] } ?? titles.firstIndex(where: { $0.contains(q) }).map { kids[$0] }
    }
    guard let top = findChild(mb as! AXUIElement, args[2].lowercased()), let topM = (axAttr(top, kAXChildrenAttribute) as? [AXUIElement])?.first,
          let mid = findChild(topM, args[3].lowercased()) else { jsonOut(["ok": false, "error": "menu item not found"]); exit(1) }
    var target = mid
    if args.count >= 5 && !args[4].isEmpty {
        guard let sub = (axAttr(mid, kAXChildrenAttribute) as? [AXUIElement])?.first, let leaf = findChild(sub, args[4].lowercased()) else {
            jsonOut(["ok": false, "error": "submenu item not found"]); exit(1)
        }
        target = leaf
    }
    let err = AXUIElementPerformAction(target, kAXPressAction as CFString)
    jsonOut(["ok": err == .success, "err": err.rawValue, "pressed": axAttr(target, kAXTitleAttribute) as? String ?? ""])
case "dump-ax":
    guard args.count >= 2, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "app not running"]); exit(1) }
    let t = args.count >= 3 && !args[2].isEmpty ? args[2] : nil, maxD = args.count >= 4 ? (Int(args[3]) ?? 6) : 6
    guard let win = findAXWindow(app: app, titleSubstr: t) else { jsonOut(["ok": false, "error": "no window"]); exit(1) }
    let wm = axBatch(win, [kAXPositionAttribute, kAXSizeAttribute]), orig = axPoint(wm[kAXPositionAttribute]) ?? .zero, sz = axSize(wm[kAXSizeAttribute]) ?? .zero
    var out: [[String: Any]] = []; dumpElement(win, depth: 0, maxDepth: maxD, winOrigin: orig, out: &out)
    jsonOut(["ok": true, "window_frame": ["x": Double(orig.x), "y": Double(orig.y), "w": Double(sz.width), "h": Double(sz.height)], "count": out.count, "elements": out])
case "move-pt":
    guard args.count >= 4, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: move-pt <app> <win_x> <win_y> [titleSub]"]); exit(1) }
    let wx = Double(args[2]) ?? 0, wy = Double(args[3]) ?? 0
    guard let win = findAXWindow(app: app, titleSubstr: args.count >= 5 && !args[4].isEmpty ? args[4] : nil) else { jsonOut(["ok": false, "error": "no window"]); exit(1) }
    let pt = raiseAndMove(app, win, wx, wy)
    jsonOut(["ok": true, "pid": app.processIdentifier, "win_pt": ["x": wx, "y": wy], "screen_pt": ["x": Double(pt.x), "y": Double(pt.y)]])
case "scroll-pt":
    guard args.count >= 5, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: scroll-pt <app> <win_x> <win_y> <delta_px> [steps] [titleSub]"]); exit(1) }
    let wx = Double(args[2]) ?? 0, wy = Double(args[3]) ?? 0, tot = Int32(args[4]) ?? -200, steps = max(1, args.count >= 6 ? (Int(args[5]) ?? 8) : 8)
    guard let win = findAXWindow(app: app, titleSubstr: args.count >= 7 && !args[6].isEmpty ? args[6] : nil) else { jsonOut(["ok": false, "error": "no window"]); exit(1) }
    let pt = raiseAndMove(app, win, wx, wy), src = CGEventSource(stateID: .privateState), sd = tot / Int32(steps), rem = tot - sd * Int32(steps)
    for i in 0..<steps {
        if let ev = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1, wheel1: sd + (i == 0 ? rem : 0), wheel2: 0, wheel3: 0) {
            ev.location = pt; ev.post(tap: .cgSessionEventTap)
        }
        usleep(22_000)
    }
    jsonOut(["ok": true, "pid": app.processIdentifier, "win_pt": ["x": wx, "y": wy], "delta_px": tot, "steps": steps])
case "click-pt":
    guard args.count >= 4, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: click-pt <app> <win_x> <win_y> [titleSub] [clicks]"]); exit(1) }
    let wx = Double(args[2]) ?? 0, wy = Double(args[3]) ?? 0, clicks = args.count >= 6 ? max(1, Int(args[5]) ?? 1) : 1
    guard let win = findAXWindow(app: app, titleSubstr: args.count >= 5 && !args[4].isEmpty ? args[4] : nil) else { jsonOut(["ok": false, "error": "no window"]); exit(1) }
    let pt = raiseAndMove(app, win, wx, wy), src = CGEventSource(stateID: .privateState)
    for c in 1...clicks {
        if let d = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: pt, mouseButton: .left),
           let u = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: pt, mouseButton: .left) {
            d.setIntegerValueField(.mouseEventClickState, value: Int64(c)); u.setIntegerValueField(.mouseEventClickState, value: Int64(c))
            d.post(tap: .cgSessionEventTap); usleep(45_000); u.post(tap: .cgSessionEventTap); usleep(45_000)
        }
    }
    jsonOut(["ok": true, "pid": app.processIdentifier, "win_pt": ["x": wx, "y": wy], "screen_pt": ["x": Double(pt.x), "y": Double(pt.y)], "clicks": clicks])
case "type-ascii":
    guard args.count >= 3, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: type-ascii <app> <text>"]); exit(1) }
    var asciiMap: [Character: (CGKeyCode, Bool)] = [" ": (49, false), "\n": (36, false), "\t": (48, false)]
    for (ch, kc): (Character, CGKeyCode) in [("a",0),("b",11),("c",8),("d",2),("e",14),("f",3),("g",5),("h",4),("i",34),("j",38),("k",40),("l",37),("m",46),("n",45),("o",31),("p",35),("q",12),("r",15),("s",1),("t",17),("u",32),("v",9),("w",13),("x",7),("y",16),("z",6)] {
        asciiMap[ch] = (kc, false); asciiMap[Character(ch.uppercased())] = (kc, true)
    }
    for (pair, kc): (String, CGKeyCode) in [("0)",29),("1!",18),("2@",19),("3#",20),("4$",21),("5%",23),("6^",22),("7&",26),("8*",28),("9(",25),("-_",27),("=+",24),("[{",33),("]}",30),("\\|",42),(";:",41),("'\"",39),(",<",43),(".>",47),("/?",44),("`~",50)] {
        asciiMap[pair.first!] = (kc, false); asciiMap[pair.last!] = (kc, true)
    }
    app.activate(); usleep(80_000); let src = CGEventSource(stateID: .privateState); var typed = 0
    for ch in args[2] {
        if let (kc, sh) = asciiMap[ch], let d = CGEvent(keyboardEventSource: src, virtualKey: kc, keyDown: true), let u = CGEvent(keyboardEventSource: src, virtualKey: kc, keyDown: false) {
            if sh { d.flags = .maskShift; u.flags = .maskShift }
            d.post(tap: .cgSessionEventTap); usleep(12_000); u.post(tap: .cgSessionEventTap); usleep(12_000); typed += 1
        }
    }
    jsonOut(["ok": true, "pid": app.processIdentifier, "mode": "keycodes", "length": typed])
case "click-ax":
    guard args.count >= 3, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: click-ax <app> <query> [titleSub] [role]"]); exit(1) }
    guard let win = findAXWindow(app: app, titleSubstr: args.count >= 4 && !args[3].isEmpty ? args[3] : nil),
          let el = findAXMatch(win, query: args[2], roleFilter: args.count >= 5 && !args[4].isEmpty ? args[4] : nil, depth: 0, maxDepth: 10) else {
        jsonOut(["ok": false, "error": "element not found"]); exit(1)
    }
    let err = AXUIElementPerformAction(el, kAXPressAction as CFString), m = axBatch(el, [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute])
    jsonOut(["ok": err == .success, "err": err.rawValue, "role": m[kAXRoleAttribute] as? String ?? "", "title": m[kAXTitleAttribute] as? String ?? "", "desc": m[kAXDescriptionAttribute] as? String ?? ""])
case "key":
    guard args.count >= 4, let app = matchApp(args[1]) else { jsonOut(["ok": false, "error": "usage: key <app> <keycode> <flags_int>"]); exit(1) }
    let keyCode = CGKeyCode(Int(args[2]) ?? 0), flags = CGEventFlags(rawValue: UInt64(args[3]) ?? 0)
    if !app.isActive { app.activate(); usleep(120_000) }
    let src = CGEventSource(stateID: .privateState)
    let mods: [(CGKeyCode, CGEventFlags)] = [(55,.maskCommand),(56,.maskShift),(58,.maskAlternate),(59,.maskControl)].filter { flags.contains($0.1) }
    var cur: CGEventFlags = []
    for (mk, mf) in mods {
        cur.insert(mf)
        if let fd = CGEvent(keyboardEventSource: src, virtualKey: mk, keyDown: true) { fd.type = .flagsChanged; fd.flags = cur; fd.post(tap: .cgSessionEventTap); usleep(25_000) }
    }
    if let dn = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true), let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
        dn.flags = flags; up.flags = flags; dn.post(tap: .cgSessionEventTap); usleep(35_000); up.post(tap: .cgSessionEventTap); usleep(25_000)
        for (mk, mf) in mods.reversed() {
            cur.remove(mf)
            if let fu = CGEvent(keyboardEventSource: src, virtualKey: mk, keyDown: false) { fu.type = .flagsChanged; fu.flags = cur; fu.post(tap: .cgSessionEventTap); usleep(15_000) }
        }
        jsonOut(["ok": true, "pid": app.processIdentifier, "keycode": keyCode])
    } else { jsonOut(["ok": false, "error": "failed to create CGEvent"]); exit(1) }
case "notify-theme":
    DistributedNotificationCenter.default().post(name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil); jsonOut(["ok": true])
case "inspect-png":
    guard args.count >= 2 else { exit(2) }; jsonOut(inspectImage(args[1]))
default:
    fputs("unknown cmd: \(cmd)\n", stderr); exit(2)
}
'''


def get_vuser_uid() -> int:
    try: uid = pwd.getpwnam(VUSER).pw_uid
    except KeyError: sys.exit(f"ERROR: user '{VUSER}' does not exist.")
    if uid == MILO_UID: sys.exit("FATAL SAFETY GUARD: refusing to target milo (uid 501).")
    return uid


def ensure_helper_built() -> str:
    try: self_mtime = os.stat(__file__).st_mtime_ns
    except OSError: self_mtime = 0
    stamp_path = f"{HELPER_BIN}.sha"
    try:
        bin_st = os.stat(HELPER_BIN)
        if bin_st.st_size > 0 and bin_st.st_mtime_ns >= self_mtime:
            if not os.path.exists(HELPER_SRC) or bin_st.st_mtime_ns >= os.stat(HELPER_SRC).st_mtime_ns:
                key = (bin_st.st_mtime_ns, self_mtime, len(SWIFT_HELPER_SOURCE))
                if _HELPER_MTIME_CACHE.get(HELPER_BIN) == key: return HELPER_BIN
                want = hashlib.sha256(SWIFT_HELPER_SOURCE.encode("utf-8")).hexdigest()[:16]
                if not os.path.exists(stamp_path) or Path(stamp_path).read_text().strip() == want:
                    _HELPER_MTIME_CACHE[HELPER_BIN] = key; return HELPER_BIN
    except OSError: pass
    want = hashlib.sha256(SWIFT_HELPER_SOURCE.encode("utf-8")).hexdigest()[:16]
    Path(HELPER_SRC).write_text(SWIFT_HELPER_SOURCE)
    subprocess.run(["swiftc", "-O", HELPER_SRC, "-o", HELPER_BIN], check=True, stdout=subprocess.DEVNULL)
    os.chmod(HELPER_BIN, 0o755); Path(stamp_path).write_text(want)
    try: _HELPER_MTIME_CACHE[HELPER_BIN] = (os.stat(HELPER_BIN).st_mtime_ns, self_mtime, len(SWIFT_HELPER_SOURCE))
    except OSError: pass
    return HELPER_BIN


def run_helper_in_vdesktop(*helper_args: str, as_root: bool = True) -> dict:
    uid = get_vuser_uid()
    prefix = ["sudo", "-n", "launchctl", "asuser", str(uid)] + ([] if as_root else ["sudo", "-n", "-u", VUSER])
    res = subprocess.run([*prefix, ensure_helper_built(), *helper_args], capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"helper failed ({res.returncode}): {res.stdout.strip()} {res.stderr.strip()}")
    return json.loads(res.stdout.strip())


def run_helper_local(*helper_args: str) -> dict:
    return json.loads(subprocess.run([ensure_helper_built(), *helper_args], capture_output=True, text=True, check=True).stdout.strip())


def check_milo_untouched() -> bool:
    info = run_helper_local("session")
    return bool(info.get("on_console")) and int(info.get("uid", -1)) == MILO_UID


def vdesktop_session_live() -> bool:
    uid = get_vuser_uid()
    if subprocess.run(["sudo", "-n", "launchctl", "print", f"gui/{uid}"], capture_output=True, text=True).returncode != 0:
        return False
    try:
        info = run_helper_in_vdesktop("session")
        return bool(info.get("login_done")) and not bool(info.get("on_console"))
    except Exception:
        return False


def rfb_wake_session() -> None:
    """Connect locally to 127.0.0.1:5900 via Apple DH (type 30) as safaritest to spin up gui/<uid>."""
    if not os.path.exists(CREDS_PATH): sys.exit(f"ERROR: credentials file {CREDS_PATH} missing.")
    creds = dict(line.strip().split("=", 1) for line in Path(CREDS_PATH).read_text().splitlines() if "=" in line)
    user, pw = creds["USERNAME"].encode("utf-8"), creds["PASSWORD"].encode("utf-8")
    cc = ctypes.CDLL("/usr/lib/system/libcommonCrypto.dylib")
    def recvall(sock: socket.socket, n: int) -> bytes:
        buf = bytearray()
        while len(buf) < n:
            chunk = sock.recv(n - len(buf))
            if not chunk: raise EOFError(f"EOF after {len(buf)}/{n}")
            buf.extend(chunk)
        return bytes(buf)
    s = socket.create_connection(("127.0.0.1", 5900), timeout=15)
    try:
        recvall(s, 12); s.sendall(b"RFB 003.008\n")
        if 30 not in list(recvall(s, recvall(s, 1)[0])): raise RuntimeError("RFB security type 30 unavailable")
        s.sendall(bytes([30]))
        gen, key_len = struct.unpack(">HH", recvall(s, 4))
        prime, server_pub = int.from_bytes(recvall(s, key_len), "big"), int.from_bytes(recvall(s, key_len), "big")
        priv = int.from_bytes(os.urandom(key_len), "big") % (prime - 2) + 1
        aes_key = hashlib.md5(pow(server_pub, priv, prime).to_bytes(key_len, "big")).digest()
        payload = user[:63].ljust(64, b"\x00") + pw[:63].ljust(64, b"\x00")
        out, moved = ctypes.create_string_buffer(len(payload) + 16), ctypes.c_size_t(0)
        if cc.CCCrypt(0, 0, 0x0002, aes_key, len(aes_key), None, payload, len(payload), out, len(out), ctypes.byref(moved)) != 0: raise RuntimeError("CCCrypt failed")
        s.sendall(out.raw[: moved.value] + pow(gen, priv, prime).to_bytes(key_len, "big"))
        if struct.unpack(">I", recvall(s, 4))[0] != 0: raise RuntimeError("RFB Apple-DH auth failed")
        s.sendall(b"\x01"); hdr = recvall(s, 24); recvall(s, struct.unpack(">I", hdr[20:24])[0])
        s.sendall(struct.pack(">B3xBBBBHHHBBB3x", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0))
        for _ in range(25):
            if vdesktop_session_live():
                procs = subprocess.check_output(["ps", "-u", VUSER, "-o", "comm="], text=True)
                if "Dock" in procs and "Finder" in procs: break
            time.sleep(0.5)
    finally: s.close()
    subprocess.run(["sudo", "-n", "pkill", "-u", VUSER, "-f", "UURemote"], stderr=subprocess.DEVNULL)


def resolve_app_open_target(app: str) -> str:
    low = app.lower()
    if low == "safarium": return "/Applications/Safarium.app"
    if low == "safari":
        c = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
        return c if os.path.exists(c) else "Safari"
    return app

def resolve_app_query(app: str) -> str:
    b = os.path.basename(app); return b[:-4] if b.endswith(".app") else b


def capture_window(out_path: str, app: str | None, wid: int | None, title_sub: str | None, state: str, full_screen: bool, include_shadow: bool) -> dict:
    uid, app_q, target_wid = get_vuser_uid(), resolve_app_query(app) if app else None, wid
    if not full_screen and target_wid is None:
        if not app_q: raise RuntimeError("capture requires --app, --wid, or --full-screen")
        wins = run_helper_in_vdesktop("windows", app_q)["windows"]
        if title_sub: wins = [w for w in wins if title_sub.lower() in w.get("title", "").lower()] or wins
        if not wins: raise RuntimeError(f"no on-screen window found for app '{app}' in {VUSER}")
        target_wid = int(wins[0]["wid"])
    if state == "active" and app_q: run_helper_in_vdesktop("activate", app_q, title_sub or "", str(target_wid or 0)); time.sleep(0.35)
    elif state == "inactive": run_helper_in_vdesktop("activate", "Finder", "", "0"); time.sleep(0.35)
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    sc = ["sudo", "-n", "launchctl", "asuser", str(uid), "screencapture", "-x"] + ([] if include_shadow else ["-o"]) + ([] if full_screen else ["-l", str(target_wid)])
    subprocess.run([*sc, out_path], check=True)
    subprocess.run(["sudo", "-n", "chown", f"{os.getuid()}:staff", out_path], check=True)
    metrics = run_helper_local("inspect-png", out_path)
    metrics.update({"path": os.path.abspath(out_path), "wid": target_wid, "requested_state": state}); return metrics


KEYCODES = {
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25,
    "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36,
    "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
    "tab": 48, "space": 49, "`": 50, "delete": 51, "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126,
}


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description="Isolated Virtual macOS Desktop Controller (safaritest)")
    sub = p.add_subparsers(dest="cmd", required=True)
    for name, hlp in [("status", "Inspect milo console safety & safaritest virtual desktop state"),
                      ("ensure", "Ensure safaritest virtual desktop session is live"),
                      ("unfocus", "Activate Finder inside safaritest so target app becomes genuinely INACTIVE")]:
        sub.add_parser(name, help=hlp)
    lp = sub.add_parser("launch", help="Launch app inside safaritest virtual desktop")
    lp.add_argument("app"); lp.add_argument("--url", default=None)
    lp.add_argument("--width", type=int, default=None); lp.add_argument("--height", type=int, default=None)
    lp.add_argument("--x", type=int, default=100); lp.add_argument("--y", type=int, default=100)
    lp.add_argument("--env", action="append", default=[]); lp.add_argument("--fresh", action="store_true"); lp.add_argument("--wait", type=float, default=3.0)
    sub.add_parser("windows", help="List layer-0 windows inside safaritest").add_argument("--app", default=None)
    rp = sub.add_parser("resize", help="Resize/position app window inside safaritest")
    rp.add_argument("app"); rp.add_argument("width", type=int); rp.add_argument("height", type=int)
    rp.add_argument("--x", type=int, default=100); rp.add_argument("--y", type=int, default=100); rp.add_argument("--title", default="")
    for name, hlp in [("focus", "Genuinely activate app inside safaritest"), ("close-window", "Close window via AXCloseButton")]:
        sp = sub.add_parser(name, help=hlp); sp.add_argument("app"); sp.add_argument("--title", default="")
    sub.add_parser("appearance", help="Switch Light/Dark mode strictly inside safaritest").add_argument("mode", choices=["light", "dark"])
    mp = sub.add_parser("menu", help="Press a menu bar item via AXMenuBar inside safaritest")
    mp.add_argument("app"); mp.add_argument("menu"); mp.add_argument("item"); mp.add_argument("subitem", nargs="?", default="")
    dp = sub.add_parser("dump-ax", help="Dump AXUIElement tree of an app window inside safaritest")
    dp.add_argument("app"); dp.add_argument("--title", default=""); dp.add_argument("--depth", type=int, default=6)
    ckp = sub.add_parser("click-ax", help="Press an AXUIElement matching query inside safaritest")
    ckp.add_argument("app"); ckp.add_argument("query"); ckp.add_argument("--title", default=""); ckp.add_argument("--role", default="")
    for name, hlp in [("click-pt", "Click window-relative (win_x, win_y)"), ("move-pt", "Move/hover mouse at window-relative (win_x, win_y)")]:
        sp = sub.add_parser(name, help=hlp)
        sp.add_argument("app"); sp.add_argument("win_x", type=float); sp.add_argument("win_y", type=float); sp.add_argument("--title", default="")
        if name == "click-pt": sp.add_argument("--clicks", type=int, default=1)
    spt = sub.add_parser("scroll-pt", help="Pixel-scroll at window-relative (win_x, win_y) inside safaritest")
    spt.add_argument("app"); spt.add_argument("win_x", type=float); spt.add_argument("win_y", type=float)
    spt.add_argument("delta_px", type=int); spt.add_argument("--steps", type=int, default=8); spt.add_argument("--title", default="")
    ttp = sub.add_parser("type-text", help="Type text into focused field inside safaritest")
    ttp.add_argument("app"); ttp.add_argument("text"); ttp.add_argument("--keycodes", action="store_true")
    kp = sub.add_parser("key", help="Send keyboard shortcut via cgSessionEventTap inside safaritest")
    kp.add_argument("app"); kp.add_argument("keyname")
    for f, d in [("--cmd", "mod_cmd"), ("--shift", "mod_shift"), ("--opt", "mod_opt"), ("--ctrl", "mod_ctrl")]: kp.add_argument(f, dest=d, action="store_true")
    cp = sub.add_parser("capture", help="Capture 2x Retina PNG of a window or full screen in safaritest")
    cp.add_argument("output"); cp.add_argument("--app", default=None); cp.add_argument("--wid", type=int, default=None)
    cp.add_argument("--title", default=None); cp.add_argument("--state", choices=["active", "inactive", "as-is"], default="as-is")
    cp.add_argument("--full-screen", action="store_true"); cp.add_argument("--shadow", action="store_true")
    cpp = sub.add_parser("capture-pair", help="Capture BOTH genuine ACTIVE and INACTIVE PNGs of a window")
    cpp.add_argument("app"); cpp.add_argument("active_out"); cpp.add_argument("inactive_out")
    cpp.add_argument("--wid", type=int, default=None); cpp.add_argument("--title", default=None); cpp.add_argument("--shadow", action="store_true")
    sub.add_parser("quit", help="Quit app ONLY inside safaritest").add_argument("app")
    sub.add_parser("run", help="Run command inside safaritest Aqua session").add_argument("command", nargs=argparse.REMAINDER)
    sub.add_parser("safari-sync", help="Sync safaritest native Safari Bookmarks into Safarium").add_argument("--plist", default=None)
    hp = sub.add_parser("http-server", help="Manage lightweight local HTTP test server (127.0.0.1:18765)")
    hp.add_argument("action", choices=["start", "stop", "status"]); hp.add_argument("--port", type=int, default=18765)
    return p


def main() -> None:
    args = build_parser().parse_args()
    uid, out_json = get_vuser_uid(), lambda obj: print(json.dumps(obj, indent=2, ensure_ascii=False))
    c = args.cmd
    if c == "status":
        live = vdesktop_session_live()
        return out_json({"milo_on_console": check_milo_untouched(), "vdesktop_live": live, "vdesktop": run_helper_in_vdesktop("session") if live else None})
    if c == "ensure":
        if not vdesktop_session_live(): rfb_wake_session()
        milo_ok, live = check_milo_untouched(), vdesktop_session_live()
        print(json.dumps({"milo_on_console": milo_ok, "vdesktop_live": live}, indent=2))
        sys.exit(0 if (milo_ok and live) else 1)
    if not vdesktop_session_live(): rfb_wake_session()

    as_vuser = ["sudo", "-n", "launchctl", "asuser", str(uid), "sudo", "-n", "-u", VUSER]
    aq = resolve_app_query(args.app) if hasattr(args, "app") and args.app else ""
    simple = {
        "windows": lambda: ("windows", args.app or ""), "focus": lambda: ("activate", aq, args.title),
        "unfocus": lambda: ("activate", "Finder", ""), "close-window": lambda: ("close-window", aq, args.title),
        "resize": lambda: ("resize", aq, str(args.x), str(args.y), str(args.width), str(args.height), args.title),
        "menu": lambda: ("menu", aq, args.menu, args.item, args.subitem), "dump-ax": lambda: ("dump-ax", aq, args.title, str(args.depth)),
        "click-ax": lambda: ("click-ax", aq, args.query, args.title, args.role),
        "click-pt": lambda: ("click-pt", aq, str(args.win_x), str(args.win_y), args.title, str(args.clicks)),
        "move-pt": lambda: ("move-pt", aq, str(args.win_x), str(args.win_y), args.title),
        "scroll-pt": lambda: ("scroll-pt", aq, str(args.win_x), str(args.win_y), str(args.delta_px), str(args.steps), args.title),
    }
    if c in simple: return out_json(run_helper_in_vdesktop(*simple[c]()))
    if c == "appearance":
        is_dark = args.mode == "dark"
        if is_dark: subprocess.run([*as_vuser, "defaults", "write", "-g", "AppleInterfaceStyle", "-string", "Dark"], check=True)
        else: subprocess.run([*as_vuser, "defaults", "delete", "-g", "AppleInterfaceStyle"], stderr=subprocess.DEVNULL)
        sl = f"import ctypes; s=ctypes.CDLL('/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight'); s.SLSSetAppearanceThemeLegacy.argtypes=[ctypes.c_bool]; s.SLSSetAppearanceThemeLegacy({is_dark})"
        subprocess.run([*as_vuser, "python3", "-c", sl], stderr=subprocess.DEVNULL)
        run_helper_in_vdesktop("notify-theme", as_root=False); time.sleep(0.4)
        out_json({"ok": True, "appearance": args.mode, "milo_on_console": check_milo_untouched()})
    elif c == "type-text":
        if args.keycodes and all(32 <= ord(ch) < 127 or ch in "\n\t" for ch in args.text):
            out_json(run_helper_in_vdesktop("type-ascii", aq, args.text))
        else:
            subprocess.run([*as_vuser, "pbcopy"], input=args.text.encode("utf-8"), check=True); time.sleep(0.06)
            res = run_helper_in_vdesktop("key", aq, str(KEYCODES["v"]), str(0x100000))
            res.update({"mode": "isolated-pboard-paste", "length": len(args.text)}); out_json(res)
    elif c == "key":
        kn = args.keyname.lower()
        if kn not in KEYCODES: sys.exit(f"Unknown keyname '{args.keyname}'. Supported: {sorted(KEYCODES)}")
        flags = (0x20000 if args.mod_shift else 0) | (0x40000 if args.mod_ctrl else 0) | (0x80000 if args.mod_opt else 0) | (0x100000 if args.mod_cmd else 0)
        print(json.dumps(run_helper_in_vdesktop("key", aq, str(KEYCODES[kn]), str(flags)), indent=2))
    elif c == "quit":
        subprocess.run(["sudo", "-n", "pkill", "-u", VUSER, "-x", aq], stderr=subprocess.DEVNULL); time.sleep(0.4)
        print(json.dumps({"ok": True, "quit": aq, "user": VUSER}))
    elif c == "launch":
        if args.fresh: subprocess.run(["sudo", "-n", "pkill", "-u", VUSER, "-x", aq], stderr=subprocess.DEVNULL); time.sleep(0.6)
        open_cmd = [*as_vuser, *(["env", *args.env] if args.env else []), "open", "-a", resolve_app_open_target(args.app)] + ([args.url] if args.url else [])
        subprocess.run(open_cmd, check=True)
        deadline, wins = time.time() + max(args.wait, 1.0), []
        while time.time() < deadline:
            wins = run_helper_in_vdesktop("windows", aq)["windows"]
            if wins: break
            time.sleep(0.25)
        if args.width and args.height and wins:
            run_helper_in_vdesktop("resize", aq, str(args.x), str(args.y), str(args.width), str(args.height), "")
            wins = run_helper_in_vdesktop("windows", aq)["windows"]
        if wins: run_helper_in_vdesktop("activate", aq, ""); time.sleep(0.4)
        out_json({"ok": bool(wins), "app": aq, "windows": wins, "milo_on_console": check_milo_untouched()})
    elif c == "capture":
        out_json(capture_window(args.output, args.app, args.wid, args.title, args.state, args.full_screen, args.shadow))
    elif c == "capture-pair":
        act = capture_window(args.active_out, args.app, args.wid, args.title, "active", False, args.shadow)
        inact = capture_window(args.inactive_out, args.app, act["wid"], args.title, "inactive", False, args.shadow)
        out_json({"active": act, "inactive": inact, "milo_on_console": check_milo_untouched()})
    elif c == "run":
        cmd = args.command[1:] if args.command and args.command[0] == "--" else args.command
        if not cmd: sys.exit("Usage: vdesktop_ctl.py run -- <cmd> [args...]")
        sys.exit(subprocess.run([*as_vuser, *cmd]).returncode)
    elif c == "safari-sync": out_json(sync_safari_to_safarium(uid, args.plist))
    elif c == "http-server": out_json(manage_http_server(args.action, args.port))


LOCAL_HTTP_SERVER_SCRIPT = r'''
import http.server, socketserver, sys
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18765
PAGES = {"/": ("Safarium Test Page", "Safarium Isolated Local Test Page", "Clean deterministic local test page for 1:1 Safari vs Safarium 50% overlay comparison."),
         "/page1": ("Apple — Test", "Apple Local Test Page", "Deterministic tab 1 test content for Compact and Separate tab bar pixel alignment."),
         "/page2": ("GitHub — Test", "GitHub Local Test Page", "Deterministic tab 2 test content for multi-tab alignment and overlay scrollbar testing."),
         "/page3": ("Wikipedia — Test", "Wikipedia Local Test Page", "Deterministic tab 3 test content with predictable layout and zero proxy dependency."),
         "/page4": ("Documentation — Test", "Documentation Local Test Page", "Deterministic tab 4 test content for 4-tab native Safari comparison.")}
FAVICON_SVG = b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32" rx="7" fill="#007AFF"/><circle cx="16" cy="16" r="8" fill="#FFFFFF"/></svg>'
COLORED_HTML = b'<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><title>Colored Banner \xe2\x80\x94 Test</title><style>html,body{margin:0;padding:0;background:#fff;font-family:-apple-system,sans-serif}.banner{width:100%;height:240px;background:#3B2F20;color:#fff;display:flex;align-items:center;padding:0 36px;box-sizing:border-box}.banner h1{margin:0;font-size:28px;font-weight:600}.body{padding:32px 36px;color:#1d1d1f}.box{height:120px;background:#f5f5f7;border-radius:12px;margin-bottom:16px}</style></head><body><div class="banner"><h1>Full-Bleed Dark Banner (#3B2F20)</h1></div><div class="body"><div class="box"></div><div class="box"></div><div class="box"></div></div></body></html>'
VIDEO_HTML = b'<!doctype html><html lang="en"><head><meta charset="utf-8"><title>H5 Video Codec Probe</title></head><body style="font-family:-apple-system,sans-serif;padding:32px;"><h1>H5 Video Codec Probe</h1><pre id="out">probing...</pre><script>const v=document.createElement("video"),a=v.canPlayType(\'video/mp4; codecs="avc1.42E01E, mp4a.40.2"\'),b=v.canPlayType(\'video/mp4; codecs="avc1.640028"\'),m=(typeof MediaSource!=="undefined"&&MediaSource.isTypeSupported)?MediaSource.isTypeSupported(\'video/mp4; codecs="avc1.640028"\'):false;document.getElementById("out").textContent=JSON.stringify({canPlay_avc1_mp4a:a,canPlay_avc1_high:b,mse_avc1_high:m},null,2);document.title="H5:"+a+"|MSE:"+m;</script></body></html>'
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args): pass
    def _send(self, ctype, data, extra=None):
        self.send_response(200); self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(data)))
        for k, v in (extra or []): self.send_header(k, v)
        self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path in ("/favicon.ico", "/favicon.svg"): return self._send("image/svg+xml", FAVICON_SVG)
        if path == "/download": return self._send("application/octet-stream", b"Safarium local QA test download payload\n" * 256, [("Content-Disposition", 'attachment; filename="safarium-test.bin"')])
        if path == "/colored-banner": return self._send("text/html; charset=utf-8", COLORED_HTML, [("Cache-Control", "no-store")])
        if path == "/video-test": return self._send("text/html; charset=utf-8", VIDEO_HTML, [("Cache-Control", "no-store")])
        title, heading, sub = PAGES.get(path, ("Safarium Test Page", f"Local Path {path}", "Deterministic static page served on 127.0.0.1."))
        paras = "".join(f'<p class="card">Section {i}: Deterministic content block for 1:1 native Safari vs Safarium pixel comparison.</p>' for i in range(1, 32))
        html = f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="color-scheme" content="light dark"><link rel="icon" type="image/svg+xml" href="/favicon.svg"><title>{title}</title><style>:root{{color-scheme:light dark;font-family:-apple-system,BlinkMacSystemFont,sans-serif}}body{{margin:0;padding:40px 56px;background:#fff;color:#1d1d1f;line-height:1.6}}h1{{font-size:28px;font-weight:600;margin:0 0 8px}}p.sub{{color:#6e6e73;margin:0 0 24px}}.links{{display:flex;gap:12px;margin-bottom:24px;flex-wrap:wrap}}.links a,.links button{{padding:6px 14px;border-radius:8px;border:1px solid rgba(128,128,128,0.3);background:transparent;color:#007aff;text-decoration:none;font-size:13px;cursor:pointer}}.card{{padding:14px 18px;border-radius:10px;border:1px solid #e5e5ea;background:#f5f5f7;margin:12px 0}}@media(prefers-color-scheme:dark){{body{{background:#1e1e1e;color:#f5f5f7}}.card{{background:#2c2c2e;border-color:#3a3a3c}}}}</style></head><body><h1>{heading}</h1><p class="sub">{sub}</p><div class="links"><a href="/page1">Page 1</a><a href="/page2" target="_blank">Open Page 2 (_blank)</a><a href="/page3">Page 3</a><a href="/page4">Page 4</a><a href="/download">Download Test File</a><button onclick="window.open('/page2','popup','width=640,height=480')">window.open()</button><button onclick="alert('Safarium Alert OK')">Alert</button><button onclick="confirm('Safarium Confirm OK')">Confirm</button><button onclick="prompt('Safarium Prompt','ok')">Prompt</button></div><p>Find tokens: Safarium (1) Safarium (2) Safarium (3) Safarium (4) Safarium (5) Safarium (6) Safarium (7)</p>{paras}</body></html>""".encode("utf-8")
        self._send("text/html; charset=utf-8", html, [("Cache-Control", "no-store")])
class ReusableTCPServer(socketserver.TCPServer): allow_reuse_address = True
with ReusableTCPServer(("127.0.0.1", PORT), Handler) as httpd: httpd.serve_forever()
'''


def _pid_alive(pid: int) -> bool:
    try: os.kill(pid, 0); return True
    except OSError: return False


def manage_http_server(action: str, port: int) -> dict:
    pid_file, script_file, log_file = f"/tmp/vdesktop_http_{port}.pid", f"/tmp/vdesktop_http_{port}.py", f"/tmp/vdesktop_http_{port}.log"
    existing_pid = None
    if os.path.exists(pid_file):
        try:
            p = int(Path(pid_file).read_text().strip())
            if _pid_alive(p): existing_pid = p
        except Exception: pass
    urls = [f"http://127.0.0.1:{port}{p}" for p in ("/", "/page1", "/page2", "/page3", "/page4", "/download")]
    if action == "status": return {"running": existing_pid is not None, "pid": existing_pid, "port": port, "urls": urls}
    if action == "stop":
        if existing_pid is not None:
            try: os.kill(existing_pid, signal.SIGTERM); time.sleep(0.2)
            except OSError: pass
        for f in (pid_file, script_file, log_file):
            try: os.remove(f)
            except FileNotFoundError: pass
        return {"ok": True, "stopped_pid": existing_pid, "port": port}
    if existing_pid is not None: return {"ok": True, "already_running": True, "pid": existing_pid, "port": port, "urls": urls}
    Path(script_file).write_text(LOCAL_HTTP_SERVER_SCRIPT)
    with open(log_file, "wb") as lf:
        proc = subprocess.Popen([sys.executable, script_file, str(port)], stdin=subprocess.DEVNULL, stdout=lf, stderr=lf, start_new_session=True)
    Path(pid_file).write_text(str(proc.pid))
    for _ in range(30):
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2): return {"ok": True, "pid": proc.pid, "port": port, "urls": urls}
        except OSError: time.sleep(0.1)
    raise RuntimeError(f"local HTTP server failed to bind 127.0.0.1:{port}")


def sync_safari_to_safarium(uid: int, explicit_plist: str | None) -> dict:
    """Read safaritest Safari Bookmarks.plist (or built-in CN bookmarks) and seed Safarium's Application Support JSONs 1:1."""
    user_plist = f"/Users/{VUSER}/Library/Safari/Bookmarks.plist"
    builtin_cn = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Resources/BuiltInBookmarks_CN.plist"
    builtin_en = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Resources/BuiltInBookmarks_en.plist"
    src = explicit_plist or (user_plist if subprocess.run(["sudo", "-n", "test", "-f", user_plist]).returncode == 0 else (builtin_cn if os.path.exists(builtin_cn) else builtin_en))
    plist_data = plistlib.loads(subprocess.check_output(["sudo", "-n", "cat", src]))
    now_iso = datetime.datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ")
    brands = {"apple.com": "#636366", "icloud.com": "#3498DB", "baidu.com": "#2319DC", "sogou.com": "#C23B00", "so.com": "#19B955",
              "bing.com": "#636366", "baike.baidu.com": "#2319DC", "qzone.qq.com": "#2B7DE9", "weibo.com": "#636366",
              "linkedin.com": "#636366", "dianping.com": "#636366", "tripadvisor.cn": "#636366", "sina.com.cn": "#636366", "youku.com": "#636366"}
    dom = lambda u: (lambda h: h[4:] if h.startswith("www.") else (h or u))(urllib.parse.urlparse(u).netloc.lower())
    col = lambda u: (lambda h: next((c for d, c in brands.items() if h == d or h.endswith("." + d)), "#636366"))(urllib.parse.urlparse(u).netloc.lower())

    def convert(children: list, is_fav: bool) -> list[dict]:
        items: list[dict] = []
        for ch in children:
            wt = ch.get("WebBookmarkType", "")
            if wt == "WebBookmarkTypeLeaf" and ch.get("URLString"):
                u = ch["URLString"]; t = (ch.get("URIDictionary") or {}).get("title") or ch.get("Title") or dom(u)
                items.append({"id": str(uuid.uuid4()).upper(), "title": t, "urlString": u, "isFolder": False, "children": [],
                              "iconColorHex": col(u), "isFavorite": is_fav, "createdAt": now_iso})
            elif wt == "WebBookmarkTypeList" and ch.get("Title", "文件夹") not in ("com.apple.ReadingList", "History"):
                sub = convert(ch.get("Children", []), is_fav=False)
                if sub: items.append({"id": str(uuid.uuid4()).upper(), "title": ch.get("Title", "文件夹"), "urlString": "",
                                      "isFolder": True, "children": sub, "isFavorite": False, "createdAt": now_iso})
        return items

    bms, rls, fav_count = [], [], 0
    for top in plist_data.get("Children", []):
        if top.get("WebBookmarkType") != "WebBookmarkTypeList": continue
        tn = top.get("Title", "")
        if tn == "BookmarksBar":
            favs = convert(top.get("Children", []), is_fav=True); fav_count = len(favs)
            bms.append({"id": str(uuid.uuid4()).upper(), "title": "个人收藏", "urlString": "", "isFolder": True, "children": favs, "isFavorite": False, "createdAt": now_iso})
        elif tn == "com.apple.ReadingList":
            for rl in top.get("Children", []):
                u = rl.get("URLString", "")
                if u: rls.append({"id": str(uuid.uuid4()).upper(), "title": (rl.get("URIDictionary") or {}).get("title") or dom(u),
                                  "urlString": u, "summary": (rl.get("ReadingList") or {}).get("PreviewText", ""), "domain": dom(u), "isRead": False, "addedAt": now_iso})
        elif tn not in ("History", ""):
            subs = convert(top.get("Children", []), is_fav=False)
            if subs: bms.append({"id": str(uuid.uuid4()).upper(), "title": "书签菜单" if tn == "BookmarksMenu" else tn, "urlString": "", "isFolder": True, "children": subs, "isFavorite": False, "createdAt": now_iso})

    app_support = f"/Users/{VUSER}/Library/Application Support/Safarium"
    subprocess.run(["sudo", "-n", "-u", VUSER, "mkdir", "-p", app_support], check=True)
    for fname, obj in {"bookmarks.json": bms, "reading_list.json": rls, "tab_groups.json": [], "privacy_stats.json": {"totalTrackersBlocked": 0, "blockedByDomain": {}, "recentRecords": []}}.items():
        data = (json.dumps(obj, indent=2, ensure_ascii=False, sort_keys=True) + "\n").encode("utf-8")
        subprocess.run(["sudo", "-n", "-u", VUSER, "tee", os.path.join(app_support, fname)], input=data, stdout=subprocess.DEVNULL, check=True)
    return {"ok": True, "source_plist": src, "destination": app_support, "favorites_count": fav_count,
            "bookmark_folders": len(bms), "reading_list_count": len(rls), "tab_groups_count": 0, "privacy_trackers_blocked": 0}


if __name__ == "__main__":
    main()
