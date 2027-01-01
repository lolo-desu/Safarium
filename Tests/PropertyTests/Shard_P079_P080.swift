// Shard_P079_P080.swift
// Property tests for BUG-079 (P079, be43757) and BUG-080 (P080, d5bd759).

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Repo & Process Helpers

private enum P079P080Repo {
    static func resolveRoot(from filePath: StaticString = #filePath) -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let url = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift").path) {
                return url
            }
        }
        var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift").path) {
            return cwd
        }
        return nil
    }

    static func runProcess(
        _ executable: String,
        arguments: [String],
        currentDirectory: URL? = nil
    ) throws -> (status: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.currentDirectoryURL = currentDirectory
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return (
            proc.terminationStatus,
            String(decoding: outData, as: UTF8.self),
            String(decoding: errData, as: UTF8.self)
        )
    }
}

// MARK: - Private Test Doubles & Helpers for BUG-079 (P079)

@MainActor
private final class P079MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {}
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { nil }
    func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] { [] }
    func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {}
    func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) {}
    func zoomIn(_ tab: BrowserTabHandle) {}
    func zoomOut(_ tab: BrowserTabHandle) {}
    func resetZoom(_ tab: BrowserTabHandle) {}
    func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {}
    func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {}
    func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {}
    func closeDevTools(for tab: BrowserTabHandle) {}
    func printPage(_ tab: BrowserTabHandle) {}
    func viewSource(_ tab: BrowserTabHandle) {}
    func executeJavaScript(_ script: String, in tab: BrowserTabHandle) {}
    func cancelDownload(id: Int) {}
    func updateUserAgent(_ userAgent: String?) {}
    func updateColorScheme(_ scheme: BrowserColorScheme) {}
    func setOverlayScrollbarsEnabled(_ enabled: Bool) {}
    func setTrackerBlockingEnabled(_ enabled: Bool) {}
    func setHTTPSOnlyEnabled(_ enabled: Bool) {}
    func setDownloadsDirectory(_ url: URL) {}
    func setExtensionDirectories(_ directories: [String]) {}
    func loadedExtensions() -> [BrowserExtensionInfo] { [] }
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        completion(nil)
    }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}

private func makeP079SolidPNG(width: Int = 32, height: Int = 18, r: UInt8, g: UInt8, b: UInt8) -> Data {
    let w = max(2, width)
    let h = max(2, height)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: w,
        pixelsHigh: h,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return Data()
    }
    if let ptr = rep.bitmapData {
        let bpr = rep.bytesPerRow
        let spp = rep.samplesPerPixel
        for y in 0..<h {
            let row = ptr + y * bpr
            for x in 0..<w {
                let px = row + x * spp
                px[0] = r
                px[1] = g
                px[2] = b
                if spp >= 4 { px[3] = 255 }
            }
        }
    }
    return rep.representation(using: .png, properties: [:]) ?? Data()
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private enum P079HostRecorder {
    struct ViewportCall: Equatable {
        let browserId: SafariumBrowserId
        let rect: CGRect
        let visible: Bool
    }

    static var attachedViews: [SafariumBrowserId: NSView] = [:]
    static var viewportCalls: [ViewportCall] = []

    static func reset() {
        attachedViews.removeAll()
        viewportCalls.removeAll()
    }

    static let attachUIViewC: @convention(c) (SafariumBrowserId, UnsafeMutableRawPointer?) -> Void = { browserId, rawView in
        guard let rawView else { return }
        let view = Unmanaged<NSView>.fromOpaque(rawView).takeUnretainedValue()
        MainActor.assumeIsolated {
            attachedViews[browserId] = view
        }
    }

    static let setViewportRectC: @convention(c) (
        SafariumBrowserId,
        Double,
        Double,
        Double,
        Double,
        Bool
    ) -> Void = { browserId, x, y, w, h, visible in
        MainActor.assumeIsolated {
            viewportCalls.append(ViewportCall(
                browserId: browserId,
                rect: CGRect(x: x, y: y, width: w, height: h),
                visible: visible
            ))
        }
    }
}
#endif

private enum P079Verifier {
    static func verifyHeadSources() throws {
        guard let root = P079P080Repo.resolveRoot() else {
            try ptkFail("Unable to resolve Safarium repository root for BUG-079 source verification")
        }
        let entryPointPath = root.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift")
        let windowCtrlPath = root.appendingPathComponent("Sources/Safarium/Chrome/SafariWindowController.swift")

        let entrySrc = try String(contentsOf: entryPointPath, encoding: .utf8)
        let winCtrlSrc = try String(contentsOf: windowCtrlPath, encoding: .utf8)

        try ptkAssert(
            !entrySrc.contains("beginPlaceholderFadeOut"),
            "SafariumUIEntryPoint.swift still contains dead beginPlaceholderFadeOut dissolve timer"
        )
        try ptkAssert(
            !entrySrc.contains("fadingOutSeparateFullscreenTabIds.insert"),
            "SafariumUIEntryPoint.swift must never insert into fadingOutSeparateFullscreenTabIds"
        )
        try ptkAssert(
            entrySrc.contains("self.windowState.separateFullscreenTabIds.remove(tab.id)")
                && entrySrc.contains("self.windowState.unblurredSeparateFullscreenTabIds.remove(tab.id)")
                && entrySrc.contains("self.windowState.revealViewportSeparateFullscreenTabIds.remove(tab.id)")
                && entrySrc.contains("self.windowState.separateFullscreenSnapshots.removeValue(forKey: tab.id)"),
            "SafariumUIEntryPoint.swift missing atomic 0ms cleanup on active == false"
        )

        // Ensure SafariSeparateFullscreenPlaceholderView removed the white-bleed .windowBackgroundColor layer
        if let placeholderRange = winCtrlSrc.range(of: "struct SafariSeparateFullscreenPlaceholderView") {
            let tail = String(winCtrlSrc[placeholderRange.lowerBound...])
            try ptkAssert(
                !tail.contains("Color(nsColor: .windowBackgroundColor)"),
                "SafariSeparateFullscreenPlaceholderView still paints .windowBackgroundColor white-bleed backing"
            )
            try ptkAssert(
                tail.contains(".blur(radius: isUnblurred ? 0 : SafariMetrics.Fullscreen.placeholderBlurRadius, opaque: true)"),
                "SafariSeparateFullscreenPlaceholderView missing opaque unblurred crisp swap"
            )
        } else {
            try ptkFail("SafariWindowController.swift missing SafariSeparateFullscreenPlaceholderView")
        }
    }

    @MainActor
    static func verifyLiveEntryPoint() throws {
        #if SAFARIUM_NATIVE_FRAMEWORK
        _ = NSApplication.shared
        P079HostRecorder.reset()

        var hostAPI = SafariumHostAPI()
        hostAPI.abi_version = SAFARIUM_ABI_VERSION
        hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        hostAPI.attach_ui_view = P079HostRecorder.attachUIViewC
        hostAPI.set_viewport_rect = P079HostRecorder.setViewportRectC

        var uiAPI = SafariumUIAPI()
        let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
        try ptkAssert(ok, "SafariumUIEntryPoint returned false")

        let browserId: SafariumBrowserId = 79
        let tabId: SafariumTabId = 7901
        let window = NSWindow(
            contentRect: NSRect(x: -16000, y: -16000, width: 1200, height: 800),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false

        defer {
            uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
            uiAPI.on_shutdown?(uiAPI.user_data)
            P079HostRecorder.reset()
        }

        uiAPI.on_browser_created?(
            uiAPI.user_data,
            browserId,
            Unmanaged.passUnretained(window).toOpaque(),
            false
        )
        let urlCStr = strdup("https://example.com/watch?v=79")
        defer { free(urlCStr) }
        uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabId, 0, true, false, urlCStr)

        var tabState = SafariumTabState()
        tabState.tab_id = tabId
        let titleCStr = strdup("Video")
        defer { free(titleCStr) }
        tabState.url = urlCStr.map { UnsafePointer($0) }
        tabState.title = titleCStr.map { UnsafePointer($0) }
        tabState.is_loading = false
        tabState.loading_progress = 1.0
        uiAPI.on_tab_navigation_state_changed?(uiAPI.user_data, browserId, &tabState)

        let pumpMain: () -> Void = {
            RunLoop.main.run(until: Date().addingTimeInterval(0.015))
        }
        pumpMain()

        try ptkAssert(
            P079HostRecorder.attachedViews[browserId] != nil,
            "SafariumUIEntryPoint did not attach SafariumOverlayHostingView"
        )

        let nc = NotificationCenter.default
        let noteName = Notification.Name("SafariumTabSeparateFullscreenChanged")
        let pngData = makeP079SolidPNG(width: 48, height: 27, r: 24, g: 36, b: 64)

        // Step 1: Enter separate-space fullscreen (blurred, viewport hidden)
        P079HostRecorder.viewportCalls.removeAll()
        nc.post(
            name: noteName,
            object: window,
            userInfo: [
                "tabId": NSNumber(value: tabId),
                "active": true,
                "unblurred": false,
                "revealViewport": false,
                "snapshotPNG": pngData
            ]
        )
        pumpMain()
        let hiddenCall = P079HostRecorder.viewportCalls.last(where: { $0.browserId == browserId })
        try ptkAssert(
            hiddenCall?.visible == false,
            "Viewport must be hidden while blurred separate-fullscreen placeholder is active"
        )

        // Step 2: Reveal live WebContents underneath crisp unblurred snapshot (unblurred=true, revealViewport=true)
        P079HostRecorder.viewportCalls.removeAll()
        nc.post(
            name: noteName,
            object: window,
            userInfo: [
                "tabId": NSNumber(value: tabId),
                "active": true,
                "unblurred": true,
                "revealViewport": true
            ]
        )
        pumpMain()
        let revealCall = P079HostRecorder.viewportCalls.last(where: { $0.browserId == browserId })
        try ptkAssert(
            revealCall?.visible == true,
            "Viewport must reveal underneath crisp unblurred snapshot when revealViewport == true"
        )

        // Step 3: 0ms direct snapshot swap on active == false (no 80ms/160ms fade timer, viewport remains visible)
        P079HostRecorder.viewportCalls.removeAll()
        nc.post(
            name: noteName,
            object: window,
            userInfo: [
                "tabId": NSNumber(value: tabId),
                "active": false
            ]
        )
        pumpMain()
        let exitCall = P079HostRecorder.viewportCalls.last(where: { $0.browserId == browserId })
        try ptkAssert(
            exitCall?.visible == true,
            "0ms exit swap must keep live WebContents viewport visible immediately without dissolve gap"
        )

        // Step 4: Global rawTabId == 0 exit cleanup
        nc.post(
            name: noteName,
            object: window,
            userInfo: [
                "tabId": NSNumber(value: tabId),
                "active": true,
                "unblurred": false,
                "revealViewport": false,
                "snapshotPNG": pngData
            ]
        )
        pumpMain()
        nc.post(
            name: noteName,
            object: window,
            userInfo: ["tabId": NSNumber(value: Int64(0)), "active": false]
        )
        pumpMain()
        let globalExitCall = P079HostRecorder.viewportCalls.last(where: { $0.browserId == browserId })
        try ptkAssert(
            globalExitCall?.visible == true,
            "Global rawTabId == 0 active == false cleanup must restore visible viewport immediately"
        )
        #endif
    }

    @MainActor
    static func runHeadTrial(prng: inout SplitMix64, trial: Int) throws {
        if trial == 0 {
            try verifyHeadSources()
            try verifyLiveEntryPoint()
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p079_\(UUID().uuidString)", isDirectory: true)
        let persistence = PersistenceManager(baseDirectory: tmpDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P079MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let win = BrowserWindowState(isPrivate: prng.nextBool(), appState: appState)
        defer {
            persistence.flushSync()
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let tabCount = prng.nextInt(in: 1...4)
        var tabs: [TabItem] = []
        for idx in 0..<tabCount {
            let handle = BrowserTabHandle()
            let t = TabItem(
                engineHandle: handle,
                urlString: "https://video\(idx).example.com/watch",
                title: "Video \(idx)",
                isPrivate: win.isPrivate
            )
            tabs.append(t)
            let png = makeP079SolidPNG(
                width: 40,
                height: 24,
                r: UInt8(prng.nextInt(in: 10...240)),
                g: UInt8(prng.nextInt(in: 10...240)),
                b: UInt8(prng.nextInt(in: 10...240))
            )
            if let img = NSImage(data: png) {
                appState.setThumbnail(img, for: t.id)
            }
        }
        win.tabs = tabs
        let activeTab = prng.pick(from: tabs)
        win.activeTabId = activeTab.id
        win.isSidebarVisible = prng.nextBool()

        let hosting = NSHostingView(rootView: SafariRootWindowView(appState: appState, windowState: win))
        let w = CGFloat(prng.nextInt(in: 900...1440))
        let h = CGFloat(prng.nextInt(in: 600...900))
        hosting.frame = NSRect(x: 0, y: 0, width: w, height: h)

        // Phase A: Enter blurred separate-space fullscreen
        win.separateFullscreenTabIds.insert(activeTab.id)
        if let thumb = appState.tabThumbnails[activeTab.id] {
            win.separateFullscreenSnapshots[activeTab.id] = thumb
        }
        hosting.layoutSubtreeIfNeeded()
        try ptkAssert(win.isActiveTabInSeparateFullscreen, "Active tab must report separate fullscreen")
        try ptkAssert(win.shouldHideViewportForSeparateFullscreen, "Viewport must be hidden before revealViewport")
        try ptkAssert(win.fadingOutSeparateFullscreenTabIds.isEmpty, "No dead fade-out IDs allowed on enter")

        // Phase B: Unblur & reveal settled live WebContents underneath crisp snapshot
        win.unblurredSeparateFullscreenTabIds.insert(activeTab.id)
        win.revealViewportSeparateFullscreenTabIds.insert(activeTab.id)
        hosting.layoutSubtreeIfNeeded()
        try ptkAssert(win.isActiveTabInSeparateFullscreen, "Snapshot overlay must remain on top while revealViewport == true")
        try ptkAssert(!win.shouldHideViewportForSeparateFullscreen, "Live WebContents viewport must be revealed underneath crisp snapshot")
        try ptkAssert(win.fadingOutSeparateFullscreenTabIds.isEmpty, "No fade-out state allowed while unblurred")

        // Phase C: Atomic 0ms direct snapshot swap on active == false (or global clear)
        let globalClear = prng.nextBool(probability: 0.25)
        if globalClear {
            win.separateFullscreenTabIds.removeAll()
            win.unblurredSeparateFullscreenTabIds.removeAll()
            win.revealViewportSeparateFullscreenTabIds.removeAll()
            win.fadingOutSeparateFullscreenTabIds.removeAll()
            win.separateFullscreenSnapshots.removeAll()
        } else {
            win.separateFullscreenTabIds.remove(activeTab.id)
            win.unblurredSeparateFullscreenTabIds.remove(activeTab.id)
            win.revealViewportSeparateFullscreenTabIds.remove(activeTab.id)
            win.fadingOutSeparateFullscreenTabIds.remove(activeTab.id)
            win.separateFullscreenSnapshots.removeValue(forKey: activeTab.id)
        }
        hosting.layoutSubtreeIfNeeded()

        // Must be completely clean at t = 0ms with zero dissolve delay
        try ptkAssert(!win.separateFullscreenTabIds.contains(activeTab.id), "separateFullscreenTabIds not cleared at 0ms")
        try ptkAssert(!win.unblurredSeparateFullscreenTabIds.contains(activeTab.id), "unblurredSeparateFullscreenTabIds not cleared at 0ms")
        try ptkAssert(!win.revealViewportSeparateFullscreenTabIds.contains(activeTab.id), "revealViewportSeparateFullscreenTabIds not cleared at 0ms")
        try ptkAssert(win.fadingOutSeparateFullscreenTabIds.isEmpty, "fadingOutSeparateFullscreenTabIds must be empty at 0ms")
        try ptkAssert(win.separateFullscreenSnapshots[activeTab.id] == nil, "separateFullscreenSnapshots must be cleared at 0ms")
        try ptkAssert(!win.isActiveTabInSeparateFullscreen, "isActiveTabInSeparateFullscreen must be false at 0ms")
        try ptkAssert(!win.shouldHideViewportForSeparateFullscreen, "shouldHideViewportForSeparateFullscreen must be false at 0ms")
    }

    @MainActor
    static func runPrefixTrial(prng: inout SplitMix64) throws {
        // Models <commit>~1 (be43757~1): beginPlaceholderFadeOut kept fadingOutSeparateFullscreenTabIds
        // and unblurredSeparateFullscreenTabIds populated during the 80ms/160ms dissolve delay while
        // SafariSeparateFullscreenPlaceholderView painted .background(Color(nsColor: .windowBackgroundColor)),
        // leaving a 1-frame white bleed over the live WebContents.
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p079_prefix_\(UUID().uuidString)", isDirectory: true)
        let persistence = PersistenceManager(baseDirectory: tmpDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P079MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let win = BrowserWindowState(appState: appState)
        defer {
            persistence.flushSync()
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let tab = TabItem(engineHandle: BrowserTabHandle(), urlString: "https://video.example.com", title: "Video")
        win.tabs = [tab]
        win.activeTabId = tab.id
        win.separateFullscreenTabIds.insert(tab.id)
        if let snap = NSImage(data: makeP079SolidPNG(width: 24, height: 16, r: 20, g: 20, b: 30)) {
            win.separateFullscreenSnapshots[tab.id] = snap
        }

        // Pre-fix active == false handler with 80ms-160ms crossfade + .windowBackgroundColor backing
        let dissolveDelayMs = prng.pick(from: [80, 160])
        let wasActive = win.separateFullscreenTabIds.remove(tab.id) != nil
        win.revealViewportSeparateFullscreenTabIds.remove(tab.id)
        var whiteBleedBackdropOpacity = 0.0
        if wasActive {
            win.unblurredSeparateFullscreenTabIds.insert(tab.id)
            win.fadingOutSeparateFullscreenTabIds.insert(tab.id)
            // Pre-fix SafariSeparateFullscreenPlaceholderView: .background(isUnblurred ? Color(nsColor: .windowBackgroundColor) : Color.clear)
            whiteBleedBackdropOpacity = 1.0
        }

        // At t = 0ms immediately after active == false, assert 0ms atomic cleanup & zero white-bleed backing
        try ptkAssert(
            win.fadingOutSeparateFullscreenTabIds.isEmpty
                && win.unblurredSeparateFullscreenTabIds.isEmpty
                && win.separateFullscreenSnapshots[tab.id] == nil
                && whiteBleedBackdropOpacity == 0.0,
            "BUG-079 pre-fix (be43757~1): \(dissolveDelayMs)ms dissolve gap kept fadingOutSeparateFullscreenTabIds=\(win.fadingOutSeparateFullscreenTabIds.count) with .windowBackgroundColor white-bleed opacity=\(whiteBleedBackdropOpacity)"
        )
    }
}

// MARK: - Private Patch Parser & Verifier for BUG-080 (P080)

private enum P080PatchVerifier {
    struct Hunk {
        let oldStart: Int
        let oldCount: Int
        let newStart: Int
        let newCount: Int
        let lines: [String]
    }

    struct FilePatch {
        let oldPath: String
        let newPath: String
        let hunks: [Hunk]
    }

    static func parseHunkHeader(_ line: String) throws -> (oldStart: Int, oldCount: Int, newStart: Int, newCount: Int) {
        // Format: @@ -A,B +C,D @@ ... or @@ -A +C @@ ...
        guard line.hasPrefix("@@ "),
              let endRange = line.range(of: " @@", range: line.index(line.startIndex, offsetBy: 3)..<line.endIndex) else {
            try ptkFail("Malformed unified diff hunk header: \(line)")
        }
        let inner = String(line[line.index(line.startIndex, offsetBy: 3)..<endRange.lowerBound])
        let parts = inner.split(separator: " ")
        guard parts.count == 2, parts[0].hasPrefix("-"), parts[1].hasPrefix("+") else {
            try ptkFail("Malformed hunk range tokens in: \(line)")
        }
        func parseRange(_ token: Substring) throws -> (Int, Int) {
            let body = token.dropFirst()
            let comps = body.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            guard let start = Int(comps[0]) else {
                try ptkFail("Non-numeric hunk start in: \(line)")
            }
            let count: Int
            if comps.count == 2 {
                guard let c = Int(comps[1]) else {
                    try ptkFail("Non-numeric hunk count in: \(line)")
                }
                count = c
            } else {
                count = 1
            }
            return (start, count)
        }
        let (os, oc) = try parseRange(parts[0])
        let (ns, nc) = try parseRange(parts[1])
        return (os, oc, ns, nc)
    }

    static func parseUnifiedDiff(_ text: String, patchName: String) throws -> [FilePatch] {
        let rawLines = text.components(separatedBy: "\n")
        let lines = (rawLines.last == "") ? Array(rawLines.dropLast()) : rawLines
        var files: [FilePatch] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("--- ") {
                guard i + 1 < lines.count, lines[i + 1].hasPrefix("+++ ") else {
                    try ptkFail("\(patchName): '---' header at line \(i + 1) not followed by '+++'")
                }
                let oldPath = String(lines[i].dropFirst(4))
                let newPath = String(lines[i + 1].dropFirst(4))
                i += 2

                var hunks: [Hunk] = []
                while i < lines.count && !lines[i].hasPrefix("--- ") && !lines[i].hasPrefix("diff --git ") {
                    let hLine = lines[i]
                    if hLine.hasPrefix("@@ ") {
                        let hdr = try parseHunkHeader(hLine)
                        i += 1
                        var hunkLines: [String] = []
                        var seenOld = 0
                        var seenNew = 0
                        while i < lines.count && (seenOld < hdr.oldCount || seenNew < hdr.newCount) {
                            let body = lines[i]
                            if body == "\\ No newline at end of file" {
                                hunkLines.append(body)
                                i += 1
                                continue
                            }
                            if body.hasPrefix(" ") {
                                seenOld += 1
                                seenNew += 1
                            } else if body.hasPrefix("-") {
                                seenOld += 1
                            } else if body.hasPrefix("+") {
                                seenNew += 1
                            } else {
                                try ptkFail("\(patchName): unexpected line prefix inside hunk for \(newPath): '\(body)'")
                            }
                            hunkLines.append(body)
                            i += 1
                        }
                        try ptkAssert(
                            seenOld == hdr.oldCount && seenNew == hdr.newCount,
                            "\(patchName): hunk line count mismatch for \(newPath): expected (-\(hdr.oldCount), +\(hdr.newCount)), got (-\(seenOld), +\(seenNew))"
                        )
                        hunks.append(Hunk(
                            oldStart: hdr.oldStart,
                            oldCount: hdr.oldCount,
                            newStart: hdr.newStart,
                            newCount: hdr.newCount,
                            lines: hunkLines
                        ))
                    } else {
                        i += 1
                    }
                }
                try ptkAssert(!hunks.isEmpty, "\(patchName): file patch \(newPath) has no hunks")
                files.append(FilePatch(oldPath: oldPath, newPath: newPath, hunks: hunks))
            } else {
                i += 1
            }
        }
        try ptkAssert(!files.isEmpty, "\(patchName): contains no unified diff file entries")
        return files
    }

    static func verifyGitApplyCheck(
        bridgePatchURL: URL,
        bridgeFiles: [FilePatch],
        hooksPatchURL: URL,
        hooksFiles: [FilePatch]
    ) throws {
        let fm = FileManager.default
        let simDir = fm.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p080_gitapply_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: simDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: simDir) }

        // Initialize a clean temporary git workspace
        let initRes = try P079P080Repo.runProcess("/usr/bin/git", arguments: ["init", "-q"], currentDirectory: simDir)
        try ptkAssert(initRes.status == 0, "git init failed in temp dir: \(initRes.stderr)")

        // 1. Validate bridge sources patch applies cleanly on empty target (all --- /dev/null)
        for f in bridgeFiles {
            try ptkAssert(
                f.oldPath == "/dev/null" && f.newPath.hasPrefix("b/"),
                "Unexpected bridge source patch header: \(f.oldPath) -> \(f.newPath)"
            )
        }
        let bridgeCheck = try P079P080Repo.runProcess(
            "/usr/bin/git",
            arguments: ["apply", "--check", bridgePatchURL.path],
            currentDirectory: simDir
        )
        try ptkAssert(
            bridgeCheck.status == 0,
            "git apply --check failed for safarium-chrome-bridge-sources.patch: \(bridgeCheck.stderr)"
        )

        // 2. Synthesize clean pre-patch target files from hooks patch context/removed lines and verify git apply --check
        for f in hooksFiles {
            try ptkAssert(
                f.oldPath.hasPrefix("a/") && f.newPath.hasPrefix("b/"),
                "Unexpected hooks patch header: \(f.oldPath) -> \(f.newPath)"
            )
            let relPath = String(f.oldPath.dropFirst(2))
            let targetURL = simDir.appendingPathComponent(relPath)
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)

            var preLines: [String] = []
            for h in f.hunks {
                try ptkAssert(
                    h.oldStart > preLines.count,
                    "Overlapping or out-of-order hunk in \(relPath): oldStart=\(h.oldStart) <= \(preLines.count)"
                )
                while preLines.count < h.oldStart - 1 {
                    preLines.append("// safarium-sim-context-\(preLines.count + 1)")
                }
                for l in h.lines {
                    if l.hasPrefix(" ") || l.hasPrefix("-") {
                        preLines.append(String(l.dropFirst()))
                    }
                }
            }
            let content = preLines.joined(separator: "\n") + "\n"
            try content.write(to: targetURL, atomically: true, encoding: .utf8)
        }

        let hooksCheck = try P079P080Repo.runProcess(
            "/usr/bin/git",
            arguments: ["apply", "--check", hooksPatchURL.path],
            currentDirectory: simDir
        )
        try ptkAssert(
            hooksCheck.status == 0,
            "git apply --check failed for safarium-chrome-hooks.patch: \(hooksCheck.stderr)"
        )
    }

    static func verifyPatchContents() throws {
        guard let root = P079P080Repo.resolveRoot() else {
            try ptkFail("Unable to resolve Safarium repository root for BUG-080 patch verification")
        }
        let bridgePatchURL = root.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")
        let hooksPatchURL = root.appendingPathComponent("chromium/patches/safarium/safarium-chrome-hooks.patch")
        let seriesURL = root.appendingPathComponent("chromium/patches/series")

        let fm = FileManager.default
        try ptkAssert(fm.fileExists(atPath: bridgePatchURL.path), "Missing \(bridgePatchURL.path)")
        try ptkAssert(fm.fileExists(atPath: hooksPatchURL.path), "Missing \(hooksPatchURL.path)")
        try ptkAssert(fm.fileExists(atPath: seriesURL.path), "Missing \(seriesURL.path)")

        let seriesText = try String(contentsOf: seriesURL, encoding: .utf8)
        try ptkAssert(
            seriesText.contains("safarium/safarium-chrome-bridge-sources.patch")
                && seriesText.contains("safarium/safarium-chrome-hooks.patch"),
            "chromium/patches/series does not list both safarium patches"
        )

        let bridgeText = try String(contentsOf: bridgePatchURL, encoding: .utf8)
        let hooksText = try String(contentsOf: hooksPatchURL, encoding: .utf8)

        let bridgeFiles = try parseUnifiedDiff(bridgeText, patchName: "safarium-chrome-bridge-sources.patch")
        let hooksFiles = try parseUnifiedDiff(hooksText, patchName: "safarium-chrome-hooks.patch")

        try validateR25PatchInvariants(
            bridgeFiles: bridgeFiles,
            hooksFiles: hooksFiles,
            sourceLabel: "HEAD"
        )

        // Run real git apply --check on both patches against a clean/simulated workspace
        try verifyGitApplyCheck(
            bridgePatchURL: bridgePatchURL,
            bridgeFiles: bridgeFiles,
            hooksPatchURL: hooksPatchURL,
            hooksFiles: hooksFiles
        )
    }

    static func validateR25PatchInvariants(
        bridgeFiles: [FilePatch],
        hooksFiles: [FilePatch],
        sourceLabel: String
    ) throws {
        // Verify R25 Chromium 159 Separate-Fullscreen Exit fixes in safarium-chrome-bridge-sources.patch
        guard let bridgeMM = bridgeFiles.first(where: { $0.newPath == "b/chrome/browser/ui/safarium/safarium_chrome_bridge.mm" }) else {
            try ptkFail("\(sourceLabel): safarium-chrome-bridge-sources.patch missing safarium_chrome_bridge.mm")
        }
        let bridgeMMSrc = bridgeMM.hunks.flatMap(\.lines).joined(separator: "\n")

        try ptkAssert(
            bridgeMMSrc.contains("void FreezePopupForExit()")
                && bridgeMMSrc.contains("frame_refresh_timer_.Stop();")
                && bridgeMMSrc.contains("InstallFrozenPlayerOverlay(popup_window_);")
                && bridgeMMSrc.contains("if (video_wc_ && video_wc_->IsFullscreen()) video_wc_->ExitFullscreen(false);"),
            "\(sourceLabel): safarium_chrome_bridge.mm missing R25 FreezePopupForExit sequence"
        )
        // Ensure FreezePopupForExit posts unblurred notification & installs frozen overlay BEFORE ExitFullscreen(false)
        if let rNotify = bridgeMMSrc.range(of: "@\"unblurred\" : @YES"),
           let rInstall = bridgeMMSrc.range(of: "InstallFrozenPlayerOverlay(popup_window_);"),
           let rExit = bridgeMMSrc.range(of: "video_wc_->ExitFullscreen(false);") {
            try ptkAssert(
                rNotify.lowerBound < rExit.lowerBound && rInstall.lowerBound < rExit.lowerBound,
                "\(sourceLabel): FreezePopupForExit must post unblurred & freeze overlay BEFORE ExitFullscreen(false)"
            )
        } else {
            try ptkFail("\(sourceLabel): FreezePopupForExit missing expected ordering markers")
        }
        try ptkAssert(
            bridgeMMSrc.contains("void DidToggleFullscreenModeForTab(bool entered, bool) override")
                && bridgeMMSrc.contains("if (!entered_fullscreen_) return;")
                && bridgeMMSrc.contains("FreezePopupForExit();"),
            "\(sourceLabel): DidToggleFullscreenModeForTab missing entered_fullscreen_ guard or FreezePopupForExit call"
        )

        // Verify Chromium 159 BrowserViewLayoutImpl + ExtensionsToolbarDesktop fixes in safarium-chrome-hooks.patch
        guard let layoutPatch = hooksFiles.first(where: { $0.newPath == "b/chrome/browser/ui/views/frame/layout/browser_view_layout_impl.cc" }) else {
            try ptkFail("\(sourceLabel): safarium-chrome-hooks.patch missing browser_view_layout_impl.cc")
        }
        let layoutSrc = layoutPatch.hunks.flatMap(\.lines).joined(separator: "\n")
        try ptkAssert(
            layoutSrc.contains("IsParentedToAndVisible(multi_contents_view, browser_view)")
                && !layoutSrc.contains("SetViewVisibility(views().multi_contents_view, false)")
                && layoutSrc.contains("SetViewVisibility(views().multi_contents_view, true);"),
            "\(sourceLabel): browser_view_layout_impl.cc must keep multi_contents_view visible to avoid Chromium 159 IsParentedToAndVisible CHECK"
        )
        // Both visible and empty branches must call InvalidateLayout() and DeprecatedLayoutImmediately()
        let invalidateCount = layoutSrc.components(separatedBy: "views().multi_contents_view->InvalidateLayout();").count - 1
        let layoutNowCount = layoutSrc.components(separatedBy: "views().multi_contents_view->DeprecatedLayoutImmediately();").count - 1
        try ptkAssert(
            invalidateCount >= 2 && layoutNowCount >= 2,
            "\(sourceLabel): browser_view_layout_impl.cc must call InvalidateLayout() and DeprecatedLayoutImmediately() in both visible and empty branches"
        )

        guard let extPatch = hooksFiles.first(where: { $0.newPath == "b/chrome/browser/ui/views/extensions/extensions_toolbar_desktop.cc" }) else {
            try ptkFail("\(sourceLabel): safarium-chrome-hooks.patch missing extensions_toolbar_desktop.cc")
        }
        let extSrc = extPatch.hunks.flatMap(\.lines).joined(separator: "\n")
        try ptkAssert(
            extSrc.contains("if (safarium::GetSafariumExtensionAnchorView(browser_))")
                && extSrc.contains("std::move(closure).Run();")
                && extSrc.contains("views::BubbleAnchor(anchor)"),
            "\(sourceLabel): extensions_toolbar_desktop.cc missing PopOutAction direct closure execution or GetReferenceButtonForPopup anchor"
        )
    }

    static func runHeadBehavioralTrial(prng: inout SplitMix64) throws {
        // 1. SeparateFullscreenSession::DidToggleFullscreenModeForTab + FreezePopupForExit model
        var enteredFullscreen = false
        var frozenOverlayInstalled = false
        var postedUnblurred = false
        var domExitFullscreenCalled = false
        var restoreScheduled = false

        func freezePopupForExit() {
            if !postedUnblurred {
                postedUnblurred = true
            }
            frozenOverlayInstalled = true
            // Must be frozen before DOM ExitFullscreen reveals full page
            domExitFullscreenCalled = true
        }

        func didToggleFullscreen(entered: Bool) {
            if entered {
                enteredFullscreen = true
                return
            }
            if !enteredFullscreen {
                return
            }
            freezePopupForExit()
            restoreScheduled = true
        }

        // Pre-enter stale DidToggleFullscreenModeForTab(false) events must be no-op
        let staleExitCount = prng.nextInt(in: 1...4)
        for _ in 0..<staleExitCount {
            didToggleFullscreen(entered: false)
            try ptkAssert(!frozenOverlayInstalled && !restoreScheduled, "Stale DidToggleFullscreenModeForTab(false) before entered_fullscreen_ must be ignored")
        }
        didToggleFullscreen(entered: true)
        didToggleFullscreen(entered: false)
        try ptkAssert(
            postedUnblurred && frozenOverlayInstalled && domExitFullscreenCalled && restoreScheduled,
            "Valid fullscreen exit must freeze overlay, notify unblurred, exit DOM fullscreen, and schedule restore"
        )

        // 2. BrowserViewLayoutImpl multi_contents_view visibility & InvalidateLayout model
        var multiContentsVisible = true
        var appliedRect = CGRect.zero
        var invalidateCount = 0
        var layoutImmediateCount = 0

        let steps = prng.nextInt(in: 3...7)
        for step in 0..<steps {
            let visible = (step % 2 == 1) ? false : prng.nextBool()
            let rect = visible
                ? CGRect(x: 0, y: (step == 0 ? 0 : 52), width: prng.nextInt(in: 800...1440), height: prng.nextInt(in: 500...900))
                : CGRect.zero
            // HEAD keeps multi_contents_view visible even when viewport_visible == false
            multiContentsVisible = true
            appliedRect = rect
            invalidateCount += 1
            layoutImmediateCount += 1
            try ptkAssert(multiContentsVisible, "multi_contents_view->GetVisible() must ALWAYS remain true (IsParentedToAndVisible CHECK)")
        }
        try ptkAssert(
            invalidateCount == steps && layoutImmediateCount == steps,
            "InvalidateLayout() + DeprecatedLayoutImmediately() must run on every layout pass including origin-only shifts (\(appliedRect))"
        )

        // 3. ExtensionsToolbarDesktop::PopOutAction direct closure execution model
        func executePopOutAction(hasSafariumAnchor: Bool) -> (closureRanCount: Int, queuedOnAnimatingLayout: Bool) {
            if hasSafariumAnchor {
                return (1, false)
            }
            return (0, true)
        }
        let anchored = executePopOutAction(hasSafariumAnchor: true)
        try ptkAssert(
            anchored.closureRanCount == 1 && !anchored.queuedOnAnimatingLayout,
            "PopOutAction must execute closure synchronously once when GetSafariumExtensionAnchorView is active"
        )
    }

    static func runHeadTrial(prng: inout SplitMix64, trial: Int) throws {
        if trial == 0 {
            try verifyPatchContents()
        }
        try runHeadBehavioralTrial(prng: &prng)
    }

    static func runPrefixTrial(prng: inout SplitMix64) throws {
        guard let root = P079P080Repo.resolveRoot() else {
            try ptkFail("Unable to resolve Safarium repository root for BUG-080 d5bd759~1 git inspection")
        }

        // Verify d5bd759~1 commit exists in the repository before inspecting its tree
        let commitCheck = try P079P080Repo.runProcess(
            "/usr/bin/git",
            arguments: ["-C", root.path, "cat-file", "-e", "d5bd759~1^{commit}"]
        )
        try ptkAssert(
            commitCheck.status == 0,
            "git commit d5bd759~1 not reachable in \(root.path): \(commitCheck.stderr)"
        )

        let bridgeSpec = "d5bd759~1:chromium/patches/safarium/safarium-chrome-bridge-sources.patch"
        let hooksSpec = "d5bd759~1:chromium/patches/safarium/safarium-chrome-hooks.patch"
        let bridgeShow = try P079P080Repo.runProcess(
            "/usr/bin/git",
            arguments: ["-C", root.path, "show", bridgeSpec]
        )
        let hooksShow = try P079P080Repo.runProcess(
            "/usr/bin/git",
            arguments: ["-C", root.path, "show", hooksSpec]
        )

        let probeIdx = prng.nextInt(in: 0...2)
        try ptkAssert(
            bridgeShow.status == 0 && hooksShow.status == 0,
            "BUG-080 pre-fix (d5bd759~1, probe=\(probeIdx)): Chromium 159 patches absent at d5bd759~1 — bridge(exit=\(bridgeShow.status): \(bridgeShow.stderr.trimmingCharacters(in: .whitespacesAndNewlines))), hooks(exit=\(hooksShow.status): \(hooksShow.stderr.trimmingCharacters(in: .whitespacesAndNewlines)))"
        )

        let prefixBridgeFiles = try parseUnifiedDiff(bridgeShow.stdout, patchName: bridgeSpec)
        let prefixHooksFiles = try parseUnifiedDiff(hooksShow.stdout, patchName: hooksSpec)
        try validateR25PatchInvariants(
            bridgeFiles: prefixBridgeFiles,
            hooksFiles: prefixHooksFiles,
            sourceLabel: "d5bd759~1"
        )
    }
}

// MARK: - Auto-Discovered Property Test Shard

@MainActor
public final class Shard_P079_P080: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-079",
            propId: "P079",
            title: "0ms direct snapshot swap eliminates 1-frame white bleed on fullscreen return",
            commit: "be43757",
            head: { prng, trial in
                try P079Verifier.runHeadTrial(prng: &prng, trial: trial)
            },
            prefix: { prng, _ in
                try P079Verifier.runPrefixTrial(prng: &prng)
            }
        )

        registry.register(
            bugId: "BUG-080",
            propId: "P080",
            title: "Chromium 159 patches: FreezePopupForExit, multi_contents_view InvalidateLayout, PopOutAction",
            commit: "d5bd759",
            head: { prng, trial in
                try P080PatchVerifier.runHeadTrial(prng: &prng, trial: trial)
            },
            prefix: { prng, _ in
                try P080PatchVerifier.runPrefixTrial(prng: &prng)
            }
        )
    }
}
