import AppKit
import SwiftUI

/// AppKit container view that hosts the active Chromium/CEF tab's hardware-backed `NSView`
/// and keeps its frame continuously synchronized with SwiftUI layout changes.
public final class CEFHostContainerNSView: NSView {
    public var currentHandle: BrowserTabHandle?
    public weak var engine: (any BrowserEngineProtocol)?
    private weak var embeddedWebView: NSView?
    private var lastSyncedHandle: BrowserTabHandle?
    private var lastSyncedSize: NSSize = .zero

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var isFlipped: Bool { true }

    public func attach(handle: BrowserTabHandle?, engine: any BrowserEngineProtocol) {
        self.engine = engine

        if currentHandle == handle, let existing = embeddedWebView, existing.superview === self {
            syncWebViewFrame()
            return
        }

        // Detach previous tab view without destroying it (engine owns lifecycle)
        if let prev = embeddedWebView, prev.superview === self {
            prev.removeFromSuperview()
        }
        embeddedWebView = nil
        currentHandle = handle
        lastSyncedHandle = nil
        lastSyncedSize = .zero

        guard let handle, let webView = engine.view(for: handle) else {
            return
        }

        if webView.superview !== self {
            webView.removeFromSuperview()
            webView.translatesAutoresizingMaskIntoConstraints = true
            webView.autoresizingMask = [.width, .height]
            webView.frame = bounds
            addSubview(webView)
        }
        embeddedWebView = webView
        #if !SAFARIUM_NATIVE_FRAMEWORK
        engine.showTab(handle)
        #endif
        syncWebViewFrame()
    }

    public override func layout() {
        super.layout()
        syncWebViewFrame()
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncWebViewFrame()
    }

    public override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        syncWebViewFrame()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncWebViewFrame()
    }

    public func syncWebViewFrame() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let target = NSRect(origin: .zero, size: bounds.size)
        if let webView = embeddedWebView {
            if abs(webView.frame.origin.x - target.origin.x) > 0.5
                || abs(webView.frame.origin.y - target.origin.y) > 0.5
                || abs(webView.frame.size.width - target.size.width) > 0.5
                || abs(webView.frame.size.height - target.size.height) > 0.5
            {
                webView.frame = target
            }
        }
        if let handle = currentHandle {
            let sizeChanged = abs(bounds.size.width - lastSyncedSize.width) > 0.5
                || abs(bounds.size.height - lastSyncedSize.height) > 0.5
            if handle != lastSyncedHandle || sizeChanged {
                lastSyncedHandle = handle
                lastSyncedSize = bounds.size
                engine?.resizeTab(handle, to: bounds.size)
            }
        }
    }
}

/// SwiftUI wrapper around `CEFHostContainerNSView`.
public struct CEFWebViewContainer: NSViewRepresentable {
    public let tabHandle: BrowserTabHandle?
    public let engine: any BrowserEngineProtocol

    public init(tabHandle: BrowserTabHandle?, engine: any BrowserEngineProtocol) {
        self.tabHandle = tabHandle
        self.engine = engine
    }

    public func makeNSView(context: Context) -> CEFHostContainerNSView {
        let container = CEFHostContainerNSView(frame: .zero)
        container.attach(handle: tabHandle, engine: engine)
        return container
    }

    public func updateNSView(_ nsView: CEFHostContainerNSView, context: Context) {
        let handleChanged = nsView.currentHandle != tabHandle
        nsView.attach(handle: tabHandle, engine: engine)
        if handleChanged {
            DispatchQueue.main.async { [weak nsView] in
                nsView?.syncWebViewFrame()
            }
        }
    }
}
