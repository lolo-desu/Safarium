import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
public final class SettingsStore: ObservableObject {
    public static let settingsFilename = "settings.json", startPageFilename = "start_page.json"
    @Published public var settings: BrowserSettings {
        didSet {
            guard settings != oldValue else { return }
            persistence.save(settings, to: Self.settingsFilename); syncEngineSettings(oldValue: oldValue, newValue: settings)
            if settings.colorScheme != oldValue.colorScheme { refreshAdaptiveBackgroundColorScheme() }
        }
    }
    @Published public var startPageConfig: StartPageConfig {
        didSet { guard startPageConfig != oldValue else { return }; persistence.save(startPageConfig, to: Self.startPageFilename); refreshAdaptiveBackgroundColorScheme() }
    }
    @Published public private(set) var adaptiveBackgroundColorScheme: ColorScheme? = nil
    @Published public private(set) var hasActiveStartPageWallpaper: Bool = false
    private let persistence: PersistenceManager
    private weak var engine: (any BrowserEngineProtocol)?

    public init(persistence: PersistenceManager = .shared) {
        self.persistence = persistence
        self.settings = persistence.load(BrowserSettings.self, from: Self.settingsFilename) ?? BrowserSettings()
        self.startPageConfig = persistence.load(StartPageConfig.self, from: Self.startPageFilename) ?? StartPageConfig()
        refreshAdaptiveBackgroundColorScheme()
    }
    public func refreshAdaptiveBackgroundColorScheme(systemColorScheme: ColorScheme? = nil) {
        let resolved: ColorScheme = systemColorScheme ?? (settings.colorScheme == .dark ? .dark : settings.colorScheme == .light ? .light
            : (NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light))
        let hasWallpaper = startPageConfig.showBackgroundImage && startPageConfig.backgroundPreset != .minimalSystem
        let nextScheme = StartPageBackgroundLuminance.adaptiveColorScheme(for: startPageConfig, systemColorScheme: resolved)
        if hasActiveStartPageWallpaper != hasWallpaper { hasActiveStartPageWallpaper = hasWallpaper }
        if adaptiveBackgroundColorScheme != nextScheme { adaptiveBackgroundColorScheme = nextScheme }
    }
    public func bind(engine: any BrowserEngineProtocol) { self.engine = engine; applyAllToEngine(engine) }
    public func makeEngineConfiguration() -> BrowserEngineConfiguration {
        BrowserEngineConfiguration(
            profileDirectory: BrowserEngineConfiguration.defaultProfileDirectory, downloadsDirectory: settings.downloadsDirectoryURL,
            userAgent: settings.effectiveUserAgent, colorScheme: settings.colorScheme, injectOverlayScrollbars: settings.useMacOSOverlayScrollbars,
            blockTrackersAndAds: settings.blockTrackersAndAds, httpsOnlyMode: settings.httpsOnlyMode,
            extensionDirectories: settings.enabledExtensionDirectories, enableSmoothScrolling: settings.enableSmoothScrolling200Hz, enableHardwareGPU: settings.enableHardwareGPU
        )
    }
    public func applyAllToEngine(_ engine: any BrowserEngineProtocol) {
        engine.updateUserAgent(settings.effectiveUserAgent); engine.updateColorScheme(settings.colorScheme)
        engine.setOverlayScrollbarsEnabled(settings.useMacOSOverlayScrollbars); engine.setTrackerBlockingEnabled(settings.blockTrackersAndAds)
        engine.setHTTPSOnlyEnabled(settings.httpsOnlyMode); engine.setDownloadsDirectory(settings.downloadsDirectoryURL)
        engine.setExtensionDirectories(settings.enabledExtensionDirectories); applyAppAppearance()
    }
    public func applyAppAppearance() { NSApp?.appearance = settings.colorScheme == .system ? nil : NSAppearance(named: settings.colorScheme == .light ? .aqua : .darkAqua) }
    private func syncEngineSettings(oldValue o: BrowserSettings, newValue n: BrowserSettings) {
        if o.colorScheme != n.colorScheme { applyAppAppearance(); engine?.updateColorScheme(n.colorScheme) }
        if o.effectiveUserAgent != n.effectiveUserAgent { engine?.updateUserAgent(n.effectiveUserAgent) }
        if o.useMacOSOverlayScrollbars != n.useMacOSOverlayScrollbars { engine?.setOverlayScrollbarsEnabled(n.useMacOSOverlayScrollbars) }
        if o.blockTrackersAndAds != n.blockTrackersAndAds { engine?.setTrackerBlockingEnabled(n.blockTrackersAndAds) }
        if o.httpsOnlyMode != n.httpsOnlyMode { engine?.setHTTPSOnlyEnabled(n.httpsOnlyMode) }
        if o.downloadsFolderPath != n.downloadsFolderPath { engine?.setDownloadsDirectory(n.downloadsDirectoryURL) }
        if o.enabledExtensionDirectories != n.enabledExtensionDirectories { engine?.setExtensionDirectories(n.enabledExtensionDirectories) }
    }
    public func resetToolbarToDefault() { settings.toolbarConfig = .safariDefault }
    public func addToolbarItem(_ kind: ToolbarItemKind, at index: Int? = nil) {
        if !kind.allowsMultipleInstances, settings.toolbarConfig.contains(kind) { return }
        let entry = ToolbarItemEntry(kind: kind); var items = settings.toolbarConfig.items
        if let index, index >= 0, index <= items.count { items.insert(entry, at: index) }
        else if kind == .extensions, let a = items.firstIndex(where: { $0.kind == .addressBar }) {
            items.insert(entry, at: (a > 0 && items[a - 1].kind == .flexibleSpace) ? a - 1 : a)
        } else { items.append(entry) }
        settings.toolbarConfig.items = items
    }
    public func removeToolbarItem(id: UUID) { if let i = settings.toolbarConfig.items.firstIndex(where: { $0.id == id }), !settings.toolbarConfig.items[i].kind.isRequired { settings.toolbarConfig.items.remove(at: i) } }
    public func removeToolbarItem(kind: ToolbarItemKind) { if !kind.isRequired, let i = settings.toolbarConfig.items.lastIndex(where: { $0.kind == kind }) { settings.toolbarConfig.items.remove(at: i) } }
    public func moveToolbarItem(from sourceIndex: Int, to destinationIndex: Int) {
        var items = settings.toolbarConfig.items; guard items.indices.contains(sourceIndex) else { return }
        let c = max(0, min(items.count - 1, destinationIndex)); guard sourceIndex != c else { return }
        items.insert(items.remove(at: sourceIndex), at: c); settings.toolbarConfig.items = items
    }
    public func dropToolbarKind(_ kind: ToolbarItemKind, before targetEntryId: UUID?) {
        var items = settings.toolbarConfig.items
        let entry = (!kind.allowsMultipleInstances ? items.firstIndex(where: { $0.kind == kind }).map { items.remove(at: $0) } : nil) ?? ToolbarItemEntry(kind: kind)
        if let targetEntryId, let d = items.firstIndex(where: { $0.id == targetEntryId }) { items.insert(entry, at: d) } else { items.append(entry) }
        settings.toolbarConfig.items = items
    }
    public func moveToolbarItem(id sourceId: UUID, before targetEntryId: UUID?) {
        guard sourceId != targetEntryId else { return }; var items = settings.toolbarConfig.items
        guard let s = items.firstIndex(where: { $0.id == sourceId }) else { return }; let moved = items.remove(at: s)
        if let targetEntryId, let d = items.firstIndex(where: { $0.id == targetEntryId }) { items.insert(moved, at: d) } else { items.append(moved) }
        settings.toolbarConfig.items = items
    }
    @discardableResult
    public func addUnpackedExtension(at directoryURL: URL) -> BrowserExtensionInfo? {
        let path = directoryURL.path; if let ex = settings.extensions.first(where: { $0.directoryPath == path }) { return ex }
        var name = directoryURL.lastPathComponent, version = "1.0", desc = "已解压 Chrome 扩展"
        if let data = try? Data(contentsOf: directoryURL.appendingPathComponent("manifest.json")), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let v = j["name"] as? String, !v.isEmpty, !v.hasPrefix("__MSG_") { name = v }
            if let v = j["version"] as? String, !v.isEmpty { version = v }
            if let v = j["description"] as? String, !v.isEmpty, !v.hasPrefix("__MSG_") { desc = v }
        }
        let info = BrowserExtensionInfo(id: UUID().uuidString, name: name, version: version, description: desc, directoryPath: path, isEnabled: true, isLoaded: true)
        settings.extensions.append(info); return info
    }
    public func toggleExtension(id: String) { if let idx = settings.extensions.firstIndex(where: { $0.id == id }) { settings.extensions[idx].isEnabled.toggle() } }
    public func removeExtension(id: String) { settings.extensions.removeAll { $0.id == id } }
    public func reloadExtensions() {
        engine?.setExtensionDirectories(settings.enabledExtensionDirectories)
        if let loaded = engine?.loadedExtensions(), !loaded.isEmpty {
            let paths = Set(loaded.map(\.directoryPath))
            for i in settings.extensions.indices { settings.extensions[i].isLoaded = settings.extensions[i].isEnabled && paths.contains(settings.extensions[i].directoryPath) }
        }
    }
    public func moveStartPageSection(from sourceIndex: Int, to destinationIndex: Int) {
        var order = startPageConfig.sectionOrder; guard order.indices.contains(sourceIndex) else { return }
        let c = max(0, min(order.count - 1, destinationIndex)); guard sourceIndex != c else { return }
        order.insert(order.remove(at: sourceIndex), at: c); startPageConfig.sectionOrder = order
    }
}
