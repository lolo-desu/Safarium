import AppKit
import Foundation
import SwiftUI

// MARK: - Lightweight Mock Engine for P005

@MainActor
private final class MockDownloadEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "136.0",
        cefVersion: "0",
        isGPUAccelerated: false,
        isSmoothScroll200HzEnabled: false,
        isChromeRuntime: false
    )

    private let placeholderView = NSView(frame: .zero)

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), placeholderView)
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { placeholderView }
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
}

// MARK: - Property Test Shard: BUG-005 & BUG-006

@MainActor
final class Shard_P005_P006: PropertyTestShard {
    private static let candidateExtensions: [String] = [
        ".pdf", ".zip", ".PDF", ".sh", ".dmg", ".pkg", ".exe", ".pdf.command",
        ".png", ".jpg", ".txt", ".gz", ".tar", ".app"
    ]

    private static let transitionSequences: [[BrowserDownloadState]] = [
        [.inProgress, .completed, .completed],
        [.inProgress, .inProgress, .completed, .completed, .completed],
        [.completed, .completed],
        [.inProgress, .canceled, .completed],
        [.inProgress, .interrupted, .completed],
        [.inProgress, .canceled],
        [.inProgress, .interrupted],
        [.inProgress, .inProgress]
    ]

    override class func register(into registry: PropertyTestRegistry) {
        registerP005(into: registry)
        registerP006(into: registry)
    }

    private static func isSafeExtension(_ extWithDot: String) -> Bool {
        let lower = URL(fileURLWithPath: "file\(extWithDot)").pathExtension.lowercased()
        return SafariumURL.safeAutoOpenExtensions.contains(lower)
    }

    private static func registerP005(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-005",
            propId: "P005",
            title: "Download safe auto-open",
            commit: "32272a0",
            head: { prng, trial in
                let ext: String
                let settingEnabled: Bool
                let fileExists: Bool
                let sequence: [BrowserDownloadState]

                if trial == 0 {
                    ext = ".pdf"
                    settingEnabled = true
                    fileExists = true
                    sequence = [.inProgress, .completed, .completed]
                } else {
                    ext = prng.pick(from: candidateExtensions)
                    settingEnabled = prng.nextBool()
                    fileExists = prng.nextBool()
                    sequence = prng.pick(from: transitionSequences)
                }

                let safeExt = isSafeExtension(ext)
                let filename = "artifact_\(trial)_\(prng.nextASCIIString(minLength: 3, maxLength: 8))\(ext)"

                // 1. Direct SafariumURL.shouldAutoOpenDownload checks (including edge cases)
                let syntheticPath = "/tmp/\(filename)"
                let actualDirect = SafariumURL.shouldAutoOpenDownload(
                    path: syntheticPath,
                    settingEnabled: settingEnabled,
                    fileExists: fileExists
                )
                let expectedDirect = settingEnabled && fileExists && safeExt
                try ptkAssert(
                    actualDirect == expectedDirect,
                    "shouldAutoOpenDownload(\(syntheticPath), setting=\(settingEnabled), exists=\(fileExists)) expected \(expectedDirect), got \(actualDirect)"
                )

                try ptkAssert(
                    !SafariumURL.shouldAutoOpenDownload(path: "", settingEnabled: true, fileExists: true),
                    "Empty path must never auto-open"
                )
                try ptkAssert(
                    !SafariumURL.shouldAutoOpenDownload(path: "/tmp/.pdf", settingEnabled: true, fileExists: true),
                    "Hidden dotfile '.pdf' without stem must not auto-open"
                )
                try ptkAssert(
                    !SafariumURL.shouldAutoOpenDownload(path: "/tmp/invoice.pdf.command", settingEnabled: true, fileExists: true),
                    "Double extension '.pdf.command' must not auto-open"
                )

                // 2. End-to-end AppState.engine(_:didUpdateDownload:) with injected openDownloadedFileHandler
                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_p005_\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer {
                    try? FileManager.default.removeItem(at: tmpDir)
                }

                let persistence = PersistenceManager(baseDirectory: tmpDir)
                let settingsStore = SettingsStore(persistence: persistence)
                settingsStore.settings.openSafeFilesAfterDownloading = settingEnabled
                let engine = MockDownloadEngine()
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

                var openedURLs: [URL] = []
                appState.openDownloadedFileHandler = { url in
                    openedURLs.append(url)
                }

                let fileURL = tmpDir.appendingPathComponent(filename, isDirectory: false)
                if fileExists {
                    try Data("payload".utf8).write(to: fileURL)
                }

                let downloadId = 1000 + trial
                var previouslyCompleted = false
                var expectedOpenCount = 0

                for (step, state) in sequence.enumerated() {
                    let event = BrowserDownloadEvent(
                        id: downloadId,
                        urlString: "https://example.com/\(filename)",
                        suggestedFilename: filename,
                        fullPath: fileURL.path,
                        mimeType: "application/octet-stream",
                        totalBytes: 2048,
                        receivedBytes: state == .completed ? 2048 : 1024,
                        percentComplete: state == .completed ? 100 : 50,
                        currentSpeed: state == .inProgress ? 512 : 0,
                        state: state
                    )
                    appState.engine(engine, didUpdateDownload: event)

                    let shouldTriggerNow = (state == .completed) && !previouslyCompleted && settingEnabled && fileExists && safeExt
                    if shouldTriggerNow {
                        expectedOpenCount += 1
                    }

                    try ptkAssert(
                        openedURLs.count == expectedOpenCount,
                        "Trial \(trial) step \(step) (\(state.rawValue), ext=\(ext), setting=\(settingEnabled), exists=\(fileExists)): expected \(expectedOpenCount) opens, got \(openedURLs.count)"
                    )
                    try ptkAssert(
                        openedURLs.count <= 1,
                        "Download id=\(downloadId) auto-opened more than once (\(openedURLs.count) times)"
                    )
                    if state == .completed {
                        previouslyCompleted = true
                    }
                }

                if let opened = openedURLs.first {
                    try ptkAssert(
                        opened.path == fileURL.path,
                        "Opened URL path mismatch: expected \(fileURL.path), got \(opened.path)"
                    )
                }

                persistence.flushSync()
            },
            prefix: { prng, trial in
                // Pre-fix (<commit>~1) behavior: engine(_:didUpdateDownload:) updated downloads array
                // and performed NO auto-open action when a safe download transitioned to .completed.
                let safeExt = trial == 0 ? ".pdf" : prng.pick(from: [".pdf", ".zip", ".PDF", ".png", ".txt"])
                let settingEnabled = true
                let fileExists = true

                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_p005_prefix_\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer {
                    try? FileManager.default.removeItem(at: tmpDir)
                }

                let fileURL = tmpDir.appendingPathComponent("artifact_\(trial)\(safeExt)", isDirectory: false)
                try Data("payload".utf8).write(to: fileURL)

                var downloads: [DownloadItem] = []
                var openedURLs: [URL] = []

                for state in [BrowserDownloadState.inProgress, .completed] {
                    let event = BrowserDownloadEvent(
                        id: 2000 + trial,
                        urlString: "https://example.com/file\(safeExt)",
                        suggestedFilename: fileURL.lastPathComponent,
                        fullPath: fileURL.path,
                        totalBytes: 1024,
                        receivedBytes: state == .completed ? 1024 : 512,
                        percentComplete: state == .completed ? 100 : 50,
                        state: state
                    )
                    if let idx = downloads.firstIndex(where: { $0.id == event.id }) {
                        downloads[idx] = DownloadItem(from: event, startedAt: downloads[idx].startedAt)
                    } else {
                        downloads.insert(DownloadItem(from: event), at: 0)
                    }
                    // Pre-fix (<commit>~1): no openSafeFilesAfterDownloading handling on .completed.
                    _ = settingEnabled
                    _ = fileExists
                    _ = openedURLs.count
                }

                try ptkAssert(
                    openedURLs.count == 1,
                    "Pre-fix BUG-005 failed to auto-open completed safe download \(fileURL.lastPathComponent) (opened=\(openedURLs.count))"
                )
            }
        )
    }

    private static func registerP006(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-006",
            propId: "P006",
            title: "URL field insertNewline / endEditing sync",
            commit: "32272a0",
            head: { prng, trial in
                let bindingText: String
                let fieldValue: String
                let editorValue: String

                switch trial {
                case 0:
                    bindingText = "old.com"
                    fieldValue = "new.com"
                    editorValue = "new.com"
                case 1:
                    bindingText = "old.com"
                    fieldValue = "old.com"
                    editorValue = "https://webkit.org/blog"
                case 2:
                    bindingText = "old.com"
                    fieldValue = ""
                    editorValue = "swift.org"
                default:
                    bindingText = prng.nextURLString()
                    let mode = prng.nextInt(in: 0...3)
                    let liveA = prng.nextBool() ? prng.nextURLString() : prng.nextUnicodeString(minLength: 1, maxLength: 16)
                    let liveB = prng.nextBool() ? prng.nextURLString() : prng.nextUnicodeString(minLength: 1, maxLength: 16)
                    switch mode {
                    case 0:
                        fieldValue = liveA
                        editorValue = liveA
                    case 1:
                        fieldValue = bindingText
                        editorValue = liveA
                    case 2:
                        fieldValue = ""
                        editorValue = liveA
                    default:
                        fieldValue = liveA
                        editorValue = liveB
                    }
                }

                // 1. Test insertNewline: with SafariURLTextField.Coordinator + NSTextField + NSTextView
                var boundText = bindingText
                var isFocused = true
                var committedValues: [String] = []
                var cancelCount = 0

                let urlField = SafariURLTextField(
                    text: Binding(get: { boundText }, set: { boundText = $0 }),
                    isFocused: Binding(get: { isFocused }, set: { isFocused = $0 }),
                    activeTabId: UUID(),
                    placeholder: "搜索或输入网站名称",
                    onCommit: { committedValues.append($0) },
                    onCancel: { cancelCount += 1 },
                    onMoveSelection: { _ in }
                )
                let coordinator = urlField.makeCoordinator()
                let field = NSTextField()
                field.stringValue = fieldValue
                let textView = NSTextView()
                textView.string = editorValue

                let handled = coordinator.control(
                    field,
                    textView: textView,
                    doCommandBy: #selector(NSResponder.insertNewline(_:))
                )
                let expectedCommitted: String
                if fieldValue != bindingText && !fieldValue.isEmpty {
                    expectedCommitted = fieldValue
                } else if editorValue != bindingText {
                    expectedCommitted = editorValue
                } else {
                    expectedCommitted = fieldValue.isEmpty ? bindingText : fieldValue
                }

                try ptkAssert(handled, "insertNewline: must return true")
                try ptkAssert(committedValues.count == 1, "onCommit must fire once on insertNewline:")
                try ptkAssert(
                    committedValues[0] == expectedCommitted,
                    "onCommit received '\(committedValues[0])' instead of live value '\(expectedCommitted)' (binding='\(bindingText)', field='\(fieldValue)', editor='\(editorValue)')"
                )
                try ptkAssert(
                    boundText == expectedCommitted,
                    "parent.text binding '\(boundText)' did not sync to '\(expectedCommitted)'"
                )
                try ptkAssert(cancelCount == 0, "onCancel must not fire on insertNewline:")

                // 2. Test controlTextDidEndEditing sync when field.stringValue != parent.text
                var endBoundText = bindingText
                var endFocused = true
                let endURLField = SafariURLTextField(
                    text: Binding(get: { endBoundText }, set: { endBoundText = $0 }),
                    isFocused: Binding(get: { endFocused }, set: { endFocused = $0 }),
                    activeTabId: UUID(),
                    placeholder: "搜索或输入网站名称",
                    onCommit: { _ in },
                    onCancel: {},
                    onMoveSelection: { _ in }
                )
                let endCoordinator = endURLField.makeCoordinator()
                let endField = NSTextField()
                endField.stringValue = fieldValue
                endCoordinator.controlTextDidEndEditing(
                    Notification(name: NSControl.textDidEndEditingNotification, object: endField)
                )
                try ptkAssert(
                    endBoundText == fieldValue,
                    "controlTextDidEndEditing failed to sync parent.text to field.stringValue '\(fieldValue)' (got '\(endBoundText)')"
                )
            },
            prefix: { prng, trial in
                // Pre-fix (<commit>~1) behavior: insertNewline: called `parent.onCommit(parent.text)`
                // without syncing `field.stringValue` or `textView.string`.
                let bindingText = trial == 0 ? "old.com" : "stale-\(prng.nextASCIIString(minLength: 2, maxLength: 8)).com"
                let liveFieldValue = trial == 0 ? "new.com" : "live-\(prng.nextASCIIString(minLength: 2, maxLength: 8)).com"

                var boundText = bindingText
                var committedValues: [String] = []
                let preFixOnCommit: (String) -> Void = { committedValues.append($0) }

                let field = NSTextField()
                field.stringValue = liveFieldValue

                // Pre-fix insertNewline: directly invoked `parent.onCommit(parent.text)`
                preFixOnCommit(boundText)

                try ptkAssert(
                    committedValues.first == field.stringValue,
                    "Pre-fix BUG-006 committed stale parent.text '\(boundText)' instead of live field.stringValue '\(field.stringValue)'"
                )
            }
        )
    }
}
