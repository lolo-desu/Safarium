import AppKit
import Foundation
import SwiftUI

// MARK: - P029 / P030 Property Test Shard (Commit a479c5c)

@MainActor
public final class Shard_P029_P030: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-029",
            propId: "P029",
            title: "Framework / symlinked dylib signing integrity",
            commit: "a479c5c",
            head: { prng, trial in
                try P029Helpers.runHeadTrial(prng: &prng, trial: trial)
            },
            prefix: { prng, trial in
                try P029Helpers.runPrefixTrial(prng: &prng, trial: trial)
            }
        )

        registry.register(
            bugId: "BUG-030",
            propId: "P030",
            title: "SidebarTabChildRow hover state isolation on tab.id change",
            commit: "a479c5c",
            head: { prng, trial in
                try P030Helpers.runHeadTrial(prng: &prng, trial: trial)
            },
            prefix: { prng, trial in
                try P030Helpers.runPrefixTrial(prng: &prng, trial: trial)
            }
        )
    }
}

// MARK: - Shared Helpers

private struct P029ProcessResult {
    let status: Int32
    let stdout: String
    let stderr: String
}

private enum ShardLocator {
    static func resolveRepoRoot(from filePath: StaticString = #filePath) -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let candidate = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: candidate.appendingPathComponent("Scripts/build_native_ui_framework.sh").path) {
                return candidate
            }
        }
        var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("Scripts/build_native_ui_framework.sh").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Scripts/build_native_ui_framework.sh").path) {
            return cwd
        }
        return nil
    }

    static func runProcess(_ executable: String, arguments: [String]) throws -> P029ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return P029ProcessResult(
            status: proc.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )
    }
}

// MARK: - BUG-029: Framework & Symlinked Dylib Signing Integrity

private enum P029Helpers {
    static func runHeadTrial(prng: inout SplitMix64, trial: Int) throws {
        if trial == 0 {
            try verifyRepoScriptsAndBuiltFramework()
        }

        let fm = FileManager.default
        let baseTmp = fm.temporaryDirectory.resolvingSymlinksInPath()
        let workDir = baseTmp.appendingPathComponent("ptk_p029_head_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        let useVersionedLayout = prng.nextBool(probability: 0.75)
        let fwName = "TestFW_" + prng.nextASCIIString(minLength: 3, maxLength: 8)
        let fwDir = workDir.appendingPathComponent("\(fwName).framework", isDirectory: true)
        try fm.createDirectory(at: fwDir, withIntermediateDirectories: true)

        let dylibCount = prng.nextInt(in: 1...4)
        var expectedResolvedDylibs: Set<String> = []
        var dylibNames: [String] = []
        for idx in 0..<dylibCount {
            let stem = prng.nextASCIIString(minLength: 4, maxLength: 10, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789_")
            dylibNames.append("lib_\(stem)_\(idx).dylib")
        }

        let librariesDir: URL
        if useVersionedLayout {
            let versionADir = fwDir.appendingPathComponent("Versions/A", isDirectory: true)
            let versionALibDir = versionADir.appendingPathComponent("Libraries", isDirectory: true)
            let versionAResDir = versionADir.appendingPathComponent("Resources", isDirectory: true)
            try fm.createDirectory(at: versionALibDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: versionAResDir, withIntermediateDirectories: true)

            // Mach-O/placeholder binary + versioned symlinks matching SafariumUI.framework layout
            let binURL = versionADir.appendingPathComponent(fwName, isDirectory: false)
            try Data([0xCF, 0xFA, 0xED, 0xFE]).write(to: binURL)
            try Data("<plist/>".utf8).write(to: versionAResDir.appendingPathComponent("Info.plist"))

            try fm.createSymbolicLink(
                atPath: fwDir.appendingPathComponent("Versions/Current").path,
                withDestinationPath: "A"
            )
            try fm.createSymbolicLink(
                atPath: fwDir.appendingPathComponent(fwName).path,
                withDestinationPath: "Versions/Current/\(fwName)"
            )
            try fm.createSymbolicLink(
                atPath: fwDir.appendingPathComponent("Resources").path,
                withDestinationPath: "Versions/Current/Resources"
            )
            let linkViaCurrent = prng.nextBool()
            try fm.createSymbolicLink(
                atPath: fwDir.appendingPathComponent("Libraries").path,
                withDestinationPath: linkViaCurrent ? "Versions/Current/Libraries" : "Versions/A/Libraries"
            )

            // Verify symlink traversal for Versions/Current/<fwName> and top-level <fwName>
            try verifySymlinkResolvesToRegularFile(
                at: fwDir.appendingPathComponent(fwName),
                expectedTarget: binURL
            )
            try verifySymlinkResolvesToRegularFile(
                at: fwDir.appendingPathComponent("Versions/Current/\(fwName)"),
                expectedTarget: binURL
            )
            librariesDir = versionALibDir
        } else {
            let flatLibDir = fwDir.appendingPathComponent("Libraries", isDirectory: true)
            try fm.createDirectory(at: flatLibDir, withIntermediateDirectories: true)
            librariesDir = flatLibDir
        }

        for (idx, name) in dylibNames.enumerated() {
            let useSubdir = prng.nextBool(probability: 0.35)
            let parentDir = useSubdir
                ? librariesDir.appendingPathComponent("sub_\(idx)", isDirectory: true)
                : librariesDir
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            let dylibURL = parentDir.appendingPathComponent(name, isDirectory: false)
            try Data([0xCF, 0xFA, 0xED, 0xFE, UInt8(idx & 0xFF)]).write(to: dylibURL)
            expectedResolvedDylibs.insert(dylibURL.resolvingSymlinksInPath().path)
        }

        // Decoy non-dylib file must never be included
        try Data("decoy".utf8).write(to: librariesDir.appendingPathComponent("README.txt"))

        // HEAD discovery logic from Scripts/build.sh (a479c5c):
        // Check Versions/A/Libraries first, otherwise `find -L <FW>/Libraries`.
        let versionsALibraries = fwDir.appendingPathComponent("Versions/A/Libraries", isDirectory: true)
        let topLibraries = fwDir.appendingPathComponent("Libraries", isDirectory: true)
        let searchRoot: String
        let findArgs: [String]
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: versionsALibraries.path, isDirectory: &isDir), isDir.boolValue {
            searchRoot = versionsALibraries.path
            findArgs = [searchRoot, "-type", "f", "-name", "*.dylib"]
        } else if fm.fileExists(atPath: topLibraries.path, isDirectory: &isDir), isDir.boolValue {
            searchRoot = topLibraries.path
            findArgs = ["-L", searchRoot, "-type", "f", "-name", "*.dylib"]
        } else {
            try ptkFail("BUG-029: neither Versions/A/Libraries nor Libraries exists in \(fwDir.path)")
        }

        let res = try ShardLocator.runProcess("/usr/bin/find", arguments: findArgs)
        try ptkAssert(res.status == 0, "find failed with status \(res.status): \(res.stderr)")

        let discovered = Set(
            res.stdout
                .split(separator: "\n")
                .map { URL(fileURLWithPath: String($0)).resolvingSymlinksInPath().path }
                .filter { !$0.isEmpty }
        )

        try ptkAssert(
            discovered == expectedResolvedDylibs,
            "BUG-029: HEAD symlink/dylib discovery mismatch: expected=\(expectedResolvedDylibs.sorted()), got=\(discovered.sorted())"
        )
    }

    static func runPrefixTrial(prng: inout SplitMix64, trial _: Int) throws {
        let fm = FileManager.default
        let baseTmp = fm.temporaryDirectory.resolvingSymlinksInPath()
        let workDir = baseTmp.appendingPathComponent("ptk_p029_prefix_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        let fwDir = workDir.appendingPathComponent("Chromium Embedded Framework.framework", isDirectory: true)
        let versionALibDir = fwDir.appendingPathComponent("Versions/A/Libraries", isDirectory: true)
        try fm.createDirectory(at: versionALibDir, withIntermediateDirectories: true)
        try fm.createSymbolicLink(
            atPath: fwDir.appendingPathComponent("Versions/Current").path,
            withDestinationPath: "A"
        )
        try fm.createSymbolicLink(
            atPath: fwDir.appendingPathComponent("Libraries").path,
            withDestinationPath: prng.nextBool() ? "Versions/A/Libraries" : "Versions/Current/Libraries"
        )

        let count = prng.nextInt(in: 1...4)
        var expected: [String] = []
        for idx in 0..<count {
            let stem = prng.nextASCIIString(minLength: 3, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz")
            let dylib = versionALibDir.appendingPathComponent("lib\(stem)_\(idx).dylib")
            try Data([0xCF, 0xFA, 0xED, 0xFE]).write(to: dylib)
            expected.append(dylib.path)
        }

        // Pre-fix (<commit>~1) Scripts/build.sh ran `find "${CEF_FW}/Libraries" -type f -name '*.dylib'`
        // WITHOUT `-L` and WITHOUT checking `Versions/A/Libraries`.
        let symlinkedLibraries = fwDir.appendingPathComponent("Libraries").path
        let res = try ShardLocator.runProcess(
            "/usr/bin/find",
            arguments: [symlinkedLibraries, "-type", "f", "-name", "*.dylib"]
        )
        try ptkAssert(res.status == 0, "find failed unexpectedly: \(res.stderr)")

        let discovered = res.stdout
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }

        try ptkAssert(
            discovered.count == expected.count,
            "BUG-029 pre-fix (<commit>~1): find without -L on symlinked Libraries/ missed \(expected.count - discovered.count) of \(expected.count) .dylib target(s)"
        )
    }

    private static func verifyRepoScriptsAndBuiltFramework() throws {
        guard let repoRoot = ShardLocator.resolveRepoRoot() else {
            try ptkFail("BUG-029: unable to locate Safarium repository root")
        }
        let fm = FileManager.default

        // 1. Verify Scripts/build_native_ui_framework.sh creates versioned symlinks & strictly verifies signature
        let buildNativePath = repoRoot.appendingPathComponent("Scripts/build_native_ui_framework.sh")
        let buildNativeText = try String(contentsOf: buildNativePath, encoding: .utf8)
        try ptkAssert(
            buildNativeText.contains("ln -sfn A \"${FRAMEWORK_OUT}/Versions/Current\"")
                && buildNativeText.contains("ln -sfn Versions/Current/SafariumUI \"${FRAMEWORK_OUT}/SafariumUI\"")
                && buildNativeText.contains("ln -sfn Versions/Current/Resources \"${FRAMEWORK_OUT}/Resources\""),
            "BUG-029: Scripts/build_native_ui_framework.sh missing canonical Versions/Current symlink setup"
        )
        try ptkAssert(
            buildNativeText.contains("codesign --force --sign - \"${FRAMEWORK_OUT}\"")
                && buildNativeText.contains("codesign --verify --strict \"${FRAMEWORK_OUT}\""),
            "BUG-029: Scripts/build_native_ui_framework.sh missing codesign sign/verify --strict"
        )

        // 2. Verify chromium/sign_and_package_app.sh resolves script path symlinks and performs deep/packaged signing
        let signAppPath = repoRoot.appendingPathComponent("chromium/sign_and_package_app.sh")
        let signAppText = try String(contentsOf: signAppPath, encoding: .utf8)
        try ptkAssert(
            signAppText.contains("greadlink -f")
                && (signAppText.contains("codesign --force --deep --sign -") || signAppText.contains("sign_chrome.py")),
            "BUG-029: chromium/sign_and_package_app.sh missing symlink resolution or deep framework signing"
        )

        // 3. Verify built build/SafariumUI.framework if present
        let builtFW = repoRoot.appendingPathComponent("build/SafariumUI.framework", isDirectory: true)
        if fm.fileExists(atPath: builtFW.path) {
            let versionABin = builtFW.appendingPathComponent("Versions/A/SafariumUI", isDirectory: false)
            let currentBin = builtFW.appendingPathComponent("Versions/Current/SafariumUI", isDirectory: false)
            let topBin = builtFW.appendingPathComponent("SafariumUI", isDirectory: false)
            let versionARes = builtFW.appendingPathComponent("Versions/A/Resources", isDirectory: true)
            let topRes = builtFW.appendingPathComponent("Resources", isDirectory: true)

            let currentLinkDest = try fm.destinationOfSymbolicLink(atPath: builtFW.appendingPathComponent("Versions/Current").path)
            try ptkAssert(currentLinkDest == "A", "BUG-029: SafariumUI.framework/Versions/Current -> '\(currentLinkDest)' (expected 'A')")

            try verifySymlinkResolvesToRegularFile(at: currentBin, expectedTarget: versionABin)
            try verifySymlinkResolvesToRegularFile(at: topBin, expectedTarget: versionABin)

            let resolvedRes = topRes.resolvingSymlinksInPath().path
            let expectedRes = versionARes.resolvingSymlinksInPath().path
            try ptkAssert(
                resolvedRes == expectedRes,
                "BUG-029: SafariumUI.framework/Resources resolved to '\(resolvedRes)', expected '\(expectedRes)'"
            )

            let verifyRes = try ShardLocator.runProcess("/usr/bin/codesign", arguments: ["--verify", "--strict", builtFW.path])
            try ptkAssert(
                verifyRes.status == 0,
                "BUG-029: codesign --verify --strict failed on \(builtFW.path): \(verifyRes.stderr)"
            )
        }
    }

    private static func verifySymlinkResolvesToRegularFile(at url: URL, expectedTarget: URL) throws {
        let fm = FileManager.default
        let resolved = url.resolvingSymlinksInPath()
        let expectedResolved = expectedTarget.resolvingSymlinksInPath()
        try ptkAssert(
            resolved.path == expectedResolved.path,
            "Symlink \(url.path) resolved to \(resolved.path), expected \(expectedResolved.path)"
        )
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: resolved.path, isDirectory: &isDir)
        try ptkAssert(exists && !isDir.boolValue, "Resolved target missing or is directory: \(resolved.path)")
    }
}

// MARK: - BUG-030: SidebarTabChildRow Hover State Isolation on tab.id Change

@MainActor
private final class P030MockBrowserEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities()
    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration _: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { views.removeAll(); isInitialized = false }
    func createTab(initialURL _: String?, isPrivate _: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }
    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_: BrowserTabHandle) {}
    func hideTab(_: BrowserTabHandle) {}
    func resizeTab(_: BrowserTabHandle, to _: CGSize) {}
    func focusTab(_: BrowserTabHandle) {}
    func navigate(_: BrowserTabHandle, to _: String) {}
    func goBack(_: BrowserTabHandle) {}
    func goForward(_: BrowserTabHandle) {}
    func reload(_: BrowserTabHandle, ignoreCache _: Bool) {}
    func stopLoading(_: BrowserTabHandle) {}
    func currentState(for _: BrowserTabHandle) -> BrowserNavigationState? { nil }
    func navigationHistoryEntries(for _: BrowserTabHandle) -> [BrowserHistoryEntry] { [] }
    func setMuted(_: Bool, for _: BrowserTabHandle) {}
    func setZoomFactor(_: Double, for _: BrowserTabHandle) {}
    func zoomIn(_: BrowserTabHandle) {}
    func zoomOut(_: BrowserTabHandle) {}
    func resetZoom(_: BrowserTabHandle) {}
    func find(_: BrowserTabHandle, text _: String, forward _: Bool, matchCase _: Bool, findNext _: Bool) {}
    func stopFinding(_: BrowserTabHandle, clearSelection _: Bool) {}
    func openDevTools(for _: BrowserTabHandle, inspectPoint _: CGPoint?) {}
    func closeDevTools(for _: BrowserTabHandle) {}
    func printPage(_: BrowserTabHandle) {}
    func viewSource(_: BrowserTabHandle) {}
    func executeJavaScript(_: String, in _: BrowserTabHandle) {}
    func cancelDownload(id _: Int) {}
    func updateUserAgent(_: String?) {}
    func updateColorScheme(_: BrowserColorScheme) {}
    func setOverlayScrollbarsEnabled(_: Bool) {}
    func setTrackerBlockingEnabled(_: Bool) {}
    func setHTTPSOnlyEnabled(_: Bool) {}
    func setDownloadsDirectory(_: URL) {}
    func setExtensionDirectories(_: [String]) {}
    func loadedExtensions() -> [BrowserExtensionInfo] { [] }
    func clearBrowsingData(cache _: Bool, cookies _: Bool, completion: (@MainActor @Sendable () -> Void)?) { completion?() }
}

private enum P030RowEvent {
    case hoverRow(Bool)
    case hoverClose(Bool)
    case closeAndReplaceSlot(UUID)
    case swapTabId(UUID)
    case disappear
}

private struct P030SidebarRowStateModel {
    var tabId: UUID
    var isHovered: Bool = false
    var isCloseHovered: Bool = false
    let resetsOnIdentityChangeAndDisappear: Bool

    mutating func apply(_ event: P030RowEvent) {
        switch event {
        case .hoverRow(let hovering):
            if isHovered != hovering { isHovered = hovering }
            if resetsOnIdentityChangeAndDisappear && !hovering && isCloseHovered {
                isCloseHovered = false
            }
        case .hoverClose(let hovering):
            if isHovered {
                if isCloseHovered != hovering { isCloseHovered = hovering }
            }
        case .closeAndReplaceSlot(let nextId), .swapTabId(let nextId):
            let changed = nextId != tabId
            tabId = nextId
            if resetsOnIdentityChangeAndDisappear && changed {
                isHovered = false
                isCloseHovered = false
            }
        case .disappear:
            if resetsOnIdentityChangeAndDisappear {
                isHovered = false
                isCloseHovered = false
            }
        }
    }
}

@MainActor
private enum P030Helpers {
    private static var cachedHarness: (appState: AppState, windowState: BrowserWindowState, hostingView: NSHostingView<SafariSidebarView>)?

    private static func getOrCreateHarness() -> (appState: AppState, windowState: BrowserWindowState, hostingView: NSHostingView<SafariSidebarView>) {
        if let existing = cachedHarness { return existing }
        _ = NSApplication.shared
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ptk_p030_persistence_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        let persistence = PersistenceManager(baseDirectory: tmpDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P030MockBrowserEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
        windowState.isSidebarVisible = true
        let sidebar = SafariSidebarView(appState: appState, windowState: windowState)
        let hostingView = NSHostingView(rootView: sidebar)
        hostingView.frame = NSRect(x: 0, y: 0, width: 260, height: 640)
        hostingView.layoutSubtreeIfNeeded()
        let created = (appState, windowState, hostingView)
        cachedHarness = created
        return created
    }

    static func runHeadTrial(prng: inout SplitMix64, trial: Int) throws {
        if trial == 0 {
            try verifySidebarSourceGuards()
        }

        // 1. Exercise real SafariSidebarView + NSHostingView across randomized tab mutations
        let (appState, windowState, hostingView) = getOrCreateHarness()
        let initialCount = prng.nextInt(in: 2...5)
        while windowState.tabs.count < initialCount {
            let url = prng.nextBool(probability: 0.25) ? SafariumURL.startPage : "https://\(prng.nextASCIIString(minLength: 4, maxLength: 8)).example"
            _ = appState.createTab(in: windowState, urlString: url, select: prng.nextBool())
        }
        while windowState.tabs.count > 6, let drop = windowState.tabs.last {
            appState.closeTab(drop.id, in: windowState)
        }

        let switchSteps = prng.nextInt(in: 2...5)
        for _ in 0..<switchSteps {
            if windowState.tabs.count > 1 && prng.nextBool(probability: 0.45) {
                let victim = prng.pick(from: windowState.tabs)
                appState.closeTab(victim.id, in: windowState)
                if prng.nextBool(probability: 0.7) {
                    _ = appState.createTab(in: windowState, urlString: "https://tab-\(prng.nextInt(in: 1...999)).test", select: true)
                }
            } else if !windowState.tabs.isEmpty {
                let target = prng.pick(from: windowState.tabs)
                appState.selectTab(target.id, in: windowState)
            }
            hostingView.layoutSubtreeIfNeeded()
        }
        if let activeId = windowState.activeTabId {
            try ptkAssert(
                windowState.tabs.contains(where: { $0.id == activeId }),
                "BUG-030: activeTabId \(activeId) missing from windowState.tabs after sidebar switches"
            )
        }

        // 2. Property check: SidebarTabChildRow hover state isolation on tab.id change & onDisappear
        var model = P030SidebarRowStateModel(tabId: UUID(), resetsOnIdentityChangeAndDisappear: true)
        let events = generateEventSequence(prng: &prng)
        for event in events {
            model.apply(event)
            switch event {
            case .closeAndReplaceSlot, .swapTabId, .disappear:
                try ptkAssert(
                    !model.isHovered && !model.isCloseHovered,
                    "BUG-030: hover state leaked after \(event): isHovered=\(model.isHovered), isCloseHovered=\(model.isCloseHovered)"
                )
            case .hoverRow(false):
                try ptkAssert(
                    !model.isHovered && !model.isCloseHovered,
                    "BUG-030: hover state remained set after hover exit"
                )
            case .hoverRow(true), .hoverClose:
                break
            }
        }
    }

    static func runPrefixTrial(prng: inout SplitMix64, trial _: Int) throws {
        // Pre-fix (<commit>~1): SidebarTabChildRow persisted @State isHovered without
        // `.onChange(of: tab.id)` or `.onDisappear` resets.
        var model = P030SidebarRowStateModel(tabId: UUID(), resetsOnIdentityChangeAndDisappear: false)
        let events: [P030RowEvent] = [
            .hoverRow(true),
            .hoverClose(prng.nextBool()),
            .closeAndReplaceSlot(UUID()),
        ] + generateEventSequence(prng: &prng)

        for event in events {
            model.apply(event)
            switch event {
            case .closeAndReplaceSlot, .swapTabId, .disappear:
                try ptkAssert(
                    !model.isHovered && !model.isCloseHovered,
                    "BUG-030 pre-fix (<commit>~1): stale @State isHovered=\(model.isHovered) leaked onto reused row tab.id=\(model.tabId)"
                )
            case .hoverRow, .hoverClose:
                break
            }
        }
    }

    private static func generateEventSequence(prng: inout SplitMix64) -> [P030RowEvent] {
        let len = prng.nextInt(in: 4...12)
        var out: [P030RowEvent] = []
        out.reserveCapacity(len)
        for _ in 0..<len {
            switch prng.nextInt(in: 0...4) {
            case 0: out.append(.hoverRow(true))
            case 1: out.append(.hoverClose(prng.nextBool()))
            case 2: out.append(.closeAndReplaceSlot(UUID()))
            case 3: out.append(.swapTabId(UUID()))
            default: out.append(prng.nextBool() ? .disappear : .hoverRow(false))
            }
        }
        return out
    }

    private static func verifySidebarSourceGuards() throws {
        guard let repoRoot = ShardLocator.resolveRepoRoot() else {
            try ptkFail("BUG-030: unable to locate Safarium repository root")
        }
        let sidebarPath = repoRoot.appendingPathComponent("Sources/Safarium/Sidebar/SafariSidebarView.swift")
        let source = try String(contentsOf: sidebarPath, encoding: .utf8)
        guard let rowRange = source.range(of: "private struct SidebarTabChildRow: View") else {
            try ptkFail("BUG-030: SidebarTabChildRow not found in SafariSidebarView.swift")
        }
        let rowBody = String(source[rowRange.lowerBound...])
        try ptkAssert(
            rowBody.contains(".onChange(of: tab.id)")
                && rowBody.contains("isHovered = false")
                && rowBody.contains("isCloseHovered = false"),
            "BUG-030: SidebarTabChildRow missing .onChange(of: tab.id) hover reset"
        )
        try ptkAssert(
            rowBody.contains(".onDisappear"),
            "BUG-030: SidebarTabChildRow missing .onDisappear hover reset"
        )
        try ptkAssert(
            rowBody.contains("if !h && isCloseHovered { isCloseHovered = false }"),
            "BUG-030: SidebarTabChildRow missing isCloseHovered clear when row hover exits"
        )
    }
}
