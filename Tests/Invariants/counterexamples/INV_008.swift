import AppKit
import Foundation

// MARK: - Private Helpers (INV-008)

private final class LifetimeSentinel: @unchecked Sendable {}

private final class WeakBox<T: AnyObject> {
    weak var value: T?
    init(_ value: T?) { self.value = value }
}

private enum INV008Repo {
    static func resolveRoot(from filePath: StaticString = #filePath) -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let url = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch").path) {
                return url
            }
        }
        var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch").path) {
            return cwd
        }
        return nil
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private enum INV008HostSpy {
    struct PendingVoidCall {
        let cb: SafariumVoidCallback?
        let ctx: UnsafeMutableRawPointer?
    }

    struct PendingFetchCall {
        let url: String
        let cb: SafariumFetchCallback?
        let ctx: UnsafeMutableRawPointer?
    }

    struct PendingSnapshotCall {
        let tabId: SafariumTabId
        let cb: SafariumSnapshotCallback?
        let ctx: UnsafeMutableRawPointer?
    }

    static var pendingVoidCalls: [PendingVoidCall] = []
    static var pendingFetchCalls: [PendingFetchCall] = []
    static var pendingSnapshotCalls: [PendingSnapshotCall] = []

    static func reset() {
        pendingVoidCalls.removeAll(keepingCapacity: true)
        pendingFetchCalls.removeAll(keepingCapacity: true)
        pendingSnapshotCalls.removeAll(keepingCapacity: true)
    }

    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.clear_browsing_data = { _, _, cb, ctx in
            MainActor.assumeIsolated {
                INV008HostSpy.pendingVoidCalls.append(PendingVoidCall(cb: cb, ctx: ctx))
            }
        }
        api.fetch_url = { urlPtr, cb, ctx in
            let urlStr = urlPtr.map { String(cString: $0) } ?? ""
            MainActor.assumeIsolated {
                INV008HostSpy.pendingFetchCalls.append(PendingFetchCall(url: urlStr, cb: cb, ctx: ctx))
            }
        }
        api.capture_snapshot = { tabId, cb, ctx in
            MainActor.assumeIsolated {
                INV008HostSpy.pendingSnapshotCalls.append(PendingSnapshotCall(tabId: tabId, cb: cb, ctx: ctx))
            }
        }
        return api
    }
}

@MainActor
private func bootEntryPointSession(
    hostAPI: inout SafariumHostAPI
) throws -> (
    uiAPI: SafariumUIAPI,
    weakCtrl: WeakBox<AnyObject>,
    weakAppState: WeakBox<AppState>,
    weakAdapter: WeakBox<NativeChromiumEngineAdapter>,
    onOpenNewWindow: ((Bool, String?) -> BrowserWindowState)?
) {
    var uiAPI = SafariumUIAPI()
    let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
    try ptkAssert(ok, "SafariumUIEntryPoint returned false for valid SafariumHostAPI")
    guard let userData = uiAPI.user_data else {
        try ptkFail("SafariumUIEntryPoint returned nil user_data")
    }
    let ctrlObj = Unmanaged<AnyObject>.fromOpaque(userData).takeUnretainedValue()
    var foundAppState: AppState?
    var foundAdapter: NativeChromiumEngineAdapter?
    for child in Mirror(reflecting: ctrlObj).children {
        if let app = child.value as? AppState {
            foundAppState = app
        } else if let eng = child.value as? NativeChromiumEngineAdapter {
            foundAdapter = eng
        }
    }
    guard let appState = foundAppState, let adapter = foundAdapter else {
        try ptkFail("Failed to resolve AppState/NativeChromiumEngineAdapter from SafariumNativeUIController")
    }
    return (
        uiAPI: uiAPI,
        weakCtrl: WeakBox(ctrlObj),
        weakAppState: WeakBox(appState),
        weakAdapter: WeakBox(adapter),
        onOpenNewWindow: appState.onOpenNewWindow
    )
}

@MainActor
private func verifySwiftCallbackBoxSafety() throws {
    // 1. Verify ABI version + struct_size guards.
    var badVersionHost = INV008HostSpy.makeHostAPI()
    badVersionHost.abi_version = SAFARIUM_ABI_VERSION + 1
    try ptkAssert(!NativeChromiumEngineAdapter.validateHostABI(badVersionHost), "validateHostABI must reject mismatched abi_version")

    var badSizeHost = INV008HostSpy.makeHostAPI()
    badSizeHost.struct_size = badSizeHost.struct_size - 8
    try ptkAssert(!NativeChromiumEngineAdapter.validateHostABI(badSizeHost), "validateHostABI must reject mismatched struct_size")

    var dummyUI = SafariumUIAPI()
    try ptkAssert(!SafariumUIEntryPoint(&badSizeHost, &dummyUI), "SafariumUIEntryPoint must reject mismatched struct_size")

    // 2. Verify CallbackBox cleanup on destroyTab, unregisterHostTab, and shutdown (M3a).
    INV008HostSpy.reset()
    let adapter = NativeChromiumEngineAdapter(hostAPI: INV008HostSpy.makeHostAPI())
    try adapter.initialize(configuration: BrowserEngineConfiguration())

    let (h1, _) = adapter.registerHostTab(browserId: 1, tabId: 101, initialURL: "https://example.com/1")
    let (h2, _) = adapter.registerHostTab(browserId: 1, tabId: 102, initialURL: "https://example.com/2")

    // 2a. destroyTab cancels pending SnapshotCallbackBox, invokes nil once, deallocates box, and ignores stale C reply.
    var snap1Calls = 0
    var snap1Results: [NSImage?] = []
    var weakSnap1: WeakBox<LifetimeSentinel>?
    do {
        let s1 = LifetimeSentinel()
        weakSnap1 = WeakBox(s1)
        adapter.captureSnapshot(h1) { img in
            _ = s1
            snap1Calls += 1
            snap1Results.append(img)
        }
    }
    try ptkAssert(adapter.pendingCallbackCount == 1, "Expected 1 pending callback after captureSnapshot(h1)")
    try ptkAssert(weakSnap1?.value != nil, "SnapshotCallbackBox must retain closure while pending")

    adapter.destroyTab(h1)
    try ptkAssert(adapter.pendingCallbackCount == 0, "destroyTab must release pending SnapshotCallbackBox for h1")
    try ptkAssert(snap1Calls == 1 && snap1Results.count == 1 && snap1Results[0] == nil, "destroyTab must invoke fallback nil once")
    try ptkAssert(weakSnap1?.value == nil, "destroyTab leaked SnapshotCallbackBox sentinel")

    // Simulate late C++ CopyFromSurface reply after destroyTab: must safely no-op.
    if let pending1 = INV008HostSpy.pendingSnapshotCalls.first {
        pending1.cb?(pending1.ctx, nil, 0)
    }
    try ptkAssert(snap1Calls == 1, "Stale C snapshot callback after destroyTab must not re-invoke completion")

    // 2b. unregisterHostTab cancels pending SnapshotCallbackBox for h2 without disturbing tab-less callbacks.
    var fetchCalls = 0
    var weakFetch: WeakBox<LifetimeSentinel>?
    do {
        let sf = LifetimeSentinel()
        weakFetch = WeakBox(sf)
        adapter.fetchURL("https://example.com/data") { _ in
            _ = sf
            fetchCalls += 1
        }
    }
    var clearCalls = 0
    var weakClear: WeakBox<LifetimeSentinel>?
    do {
        let sc = LifetimeSentinel()
        weakClear = WeakBox(sc)
        adapter.clearBrowsingData(cache: true, cookies: true) {
            _ = sc
            clearCalls += 1
        }
    }
    var snap2Calls = 0
    var weakSnap2: WeakBox<LifetimeSentinel>?
    do {
        let s2 = LifetimeSentinel()
        weakSnap2 = WeakBox(s2)
        adapter.captureSnapshot(h2) { _ in
            _ = s2
            snap2Calls += 1
        }
    }
    try ptkAssert(adapter.pendingCallbackCount == 3, "Expected 3 pending callbacks (fetch + clear + snap2)")

    _ = adapter.unregisterHostTab(tabId: 102)
    try ptkAssert(adapter.pendingCallbackCount == 2, "unregisterHostTab must cancel only h2's pending callback")
    try ptkAssert(snap2Calls == 1 && weakSnap2?.value == nil, "unregisterHostTab must release h2 SnapshotCallbackBox")
    try ptkAssert(weakFetch?.value != nil && weakClear?.value != nil, "unregisterHostTab must preserve tab-less callbacks")

    if INV008HostSpy.pendingSnapshotCalls.count >= 2 {
        let pending2 = INV008HostSpy.pendingSnapshotCalls[1]
        pending2.cb?(pending2.ctx, nil, 0)
    }
    try ptkAssert(snap2Calls == 1, "Stale C snapshot callback after unregisterHostTab must no-op")

    // 2c. shutdown() releases remaining VoidCallbackBox + FetchCallbackBox and ignores stale C replies.
    adapter.shutdown()
    try ptkAssert(adapter.pendingCallbackCount == 0, "shutdown must drain all pendingCallbackCount")
    try ptkAssert(fetchCalls == 1 && clearCalls == 1, "shutdown must invoke fallback completions for remaining boxes")
    try ptkAssert(weakFetch?.value == nil && weakClear?.value == nil, "shutdown leaked Void/Fetch CallbackBox sentinel")

    if let pFetch = INV008HostSpy.pendingFetchCalls.first {
        let payload: [UInt8] = [0x6f, 0x6b]
        payload.withUnsafeBufferPointer { buf in pFetch.cb?(pFetch.ctx, buf.baseAddress, buf.count, 200) }
    }
    if let pClear = INV008HostSpy.pendingVoidCalls.first {
        pClear.cb?(pClear.ctx)
    }
    try ptkAssert(fetchCalls == 1 && clearCalls == 1, "Stale C callbacks after shutdown must no-op")

    // 2d. Normal completion releases CallbackBox cleanly.
    INV008HostSpy.reset()
    let adapter2 = NativeChromiumEngineAdapter(hostAPI: INV008HostSpy.makeHostAPI())
    defer { adapter2.shutdown() }
    var normalFetchLen = -1
    var weakNormal: WeakBox<LifetimeSentinel>?
    do {
        let sn = LifetimeSentinel()
        weakNormal = WeakBox(sn)
        adapter2.fetchURL("https://example.com/ok") { data in
            _ = sn
            normalFetchLen = data?.count ?? -1
        }
    }
    try ptkAssert(adapter2.pendingCallbackCount == 1, "Expected 1 pending fetch callback")
    if let pf = INV008HostSpy.pendingFetchCalls.first {
        let bytes: [UInt8] = [1, 2, 3, 4]
        bytes.withUnsafeBufferPointer { buf in pf.cb?(pf.ctx, buf.baseAddress, buf.count, 200) }
    }
    try ptkAssert(normalFetchLen == 4 && adapter2.pendingCallbackCount == 0 && weakNormal?.value == nil, "Normal fetch completion must release CallbackBox")
}

@MainActor
private func verifyEntryPointOnOpenNewWindowAndWillTerminate(isPrivate: Bool) throws {
    INV008HostSpy.reset()
    var hostAPI = INV008HostSpy.makeHostAPI()
    var session = try bootEntryPointSession(hostAPI: &hostAPI)
    defer {
        if session.weakCtrl.value != nil {
            session.uiAPI.on_shutdown?(session.uiAPI.user_data)
        }
    }

    // 1. Posting willTerminateNotification runs flushSync() without tearing down SafariumNativeUIController.
    NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
    try ptkAssert(session.weakCtrl.value != nil, "willTerminateNotification alone only calls flushSync() and does not call onShutdown()")

    // 2. Call on_shutdown directly and release any held AppState so weakCtrl == nil and weakAppState == nil.
    session.uiAPI.on_shutdown?(session.uiAPI.user_data)
    try ptkAssert(session.weakCtrl.value == nil, "on_shutdown must clear SafariumNativeUIController.shared and deallocate controller")
    try ptkAssert(session.weakAppState.value == nil, "AppState must deallocate when controller shuts down")

    // 3. Invoke captured onOpenNewWindow AFTER self (controller) is deallocated (M3b-app fixed self! crash).
    let openedWindow = session.onOpenNewWindow?(isPrivate, "https://example.com/inv008")
    try ptkAssert(openedWindow != nil, "onOpenNewWindow after controller deallocation must not crash and must return a BrowserWindowState")
    try ptkAssert(openedWindow?.isPrivate == isPrivate, "onOpenNewWindow returned window with mismatched isPrivate")

    session.onOpenNewWindow = nil
    try ptkAssert(session.weakAdapter.value == nil, "Adapter must deallocate once captured closure is released")
}
#endif

private func verifyCppNoDestructorCounterexampleInPatch(root: URL) throws -> String {
    let patchURL = root.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")
    let patchText = try String(contentsOf: patchURL, encoding: .utf8)
    let lines = patchText.components(separatedBy: .newlines)

    let hasImplNoDestructor = lines.contains {
        $0.contains("base::NoDestructor<SafariumChromeBridgeImpl>")
    }
    let hasBridgeNoDestructor = lines.contains {
        $0.contains("base::NoDestructor<SafariumChromeBridge>")
    }
    try ptkAssert(hasImplNoDestructor && hasBridgeNoDestructor, "Patch no longer uses base::NoDestructor for SafariumChromeBridge/Impl")

    var onShutdownLineNumbers: [Int] = []
    var inImplDestructor = false
    var onShutdownOnlyInImplDestructor = true
    for (idx, line) in lines.enumerated() {
        if line.contains("SafariumChromeBridgeImpl::~SafariumChromeBridgeImpl()") {
            inImplDestructor = true
        } else if inImplDestructor && line.hasPrefix("+}") {
            inImplDestructor = false
        }
        if line.contains("ui_api_.on_shutdown") && !line.contains("void (*on_shutdown)") {
            onShutdownLineNumbers.append(idx + 1)
            if !inImplDestructor {
                onShutdownOnlyInImplDestructor = false
            }
        }
    }

    try ptkAssert(!onShutdownLineNumbers.isEmpty, "Expected ui_api_.on_shutdown call site in patch")
    try ptkAssert(onShutdownOnlyInImplDestructor, "ui_api_.on_shutdown was moved outside ~SafariumChromeBridgeImpl()")

    // Also verify aborted async C++ callbacks drop ctx without invoking callback.
    let hasUnconditionalCopyFromSurface = patchText.contains("CopyFromSurface(") && !patchText.contains("ScopedClosureRunner")
    let hasUnnotifiedClearData = patchText.contains("ClearDataRunner") && patchText.contains("~ClearDataRunner() override { if (remover_) remover_->RemoveObserver(this); }")

    return "patch=\(patchURL.lastPathComponent) base::NoDestructor<SafariumChromeBridgeImpl> makes ~SafariumChromeBridgeImpl() dead code; ui_api_.on_shutdown only at lines \(onShutdownLineNumbers) (unnotifiedClearData=\(hasUnnotifiedClearData), rawCopyFromSurface=\(hasUnconditionalCopyFromSurface))"
}

// MARK: - Auto-Discovered Invariant Shard

@MainActor
public final class INV_008_Counterexample: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-008",
            title: "C ABI Pointer, Unmanaged Context & Callback Lifetime Safety"
        ) { prng in
            guard let root = INV008Repo.resolveRoot() else {
                try ptkFail("Unable to resolve Safarium repository root")
            }

            let patchWitness = try verifyCppNoDestructorCounterexampleInPatch(root: root)

            #if SAFARIUM_NATIVE_FRAMEWORK
            // 1. Verify M3a & M3b-app Swift fixes hold on HEAD.
            try verifySwiftCallbackBoxSafety()
            try verifyEntryPointOnOpenNewWindowAndWillTerminate(isPrivate: prng.nextBool())

            // 2. Reproduce the HEAD C++ NoDestructor shutdown omission on a live SafariumUIEntryPoint session:
            //    When Chromium exits via base::NoDestructor<SafariumChromeBridgeImpl>, NSApplication.willTerminateNotification
            //    fires flushSync(), but ui_api_.on_shutdown is NEVER invoked — leaving SafariumNativeUIController.shared
            //    alive and leaking in-flight tab-less CallbackBox<T> contexts.
            INV008HostSpy.reset()
            var hostAPI = INV008HostSpy.makeHostAPI()
            let session = try bootEntryPointSession(hostAPI: &hostAPI)
            defer {
                // Clean up global singleton after reproducing the counterexample so sibling shards stay isolated.
                if session.weakCtrl.value != nil {
                    session.uiAPI.on_shutdown?(session.uiAPI.user_data)
                }
            }

            var leakedSentinel: WeakBox<LifetimeSentinel>?
            if let adapter = session.weakAdapter.value {
                let s = LifetimeSentinel()
                leakedSentinel = WeakBox(s)
                adapter.fetchURL("https://example.com/aborted-on-exit") { _ in _ = s }
                adapter.clearBrowsingData(cache: true, cookies: false) { _ = s }
            }

            // Simulate Chromium process termination under base::NoDestructor: willTerminate posts, C++ drops loaders, on_shutdown never runs.
            NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
            INV008HostSpy.reset()

            let leakedCount = session.weakAdapter.value?.pendingCallbackCount ?? -1
            let ctrlStillAlive = (session.weakCtrl.value != nil)
            let sentinelStillLeaked = (leakedSentinel?.value != nil)
            try ptkAssert(
                ctrlStillAlive && leakedCount == 2 && sentinelStillLeaked,
                "Expected NoDestructor omission to leave controller alive (\(ctrlStillAlive)) and leak 2 pending CallbackBoxes (got \(leakedCount))"
            )

            return "\(patchWitness); live_runtime: willTerminateNotification left SafariumNativeUIController alive=true & pendingCallbackCount=\(leakedCount) (sentinelLeaked=\(sentinelStillLeaked)) because on_shutdown never ran"
            #else
            return patchWitness
            #endif
        }
    }
}
