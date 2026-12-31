import AppKit
import Combine
import Foundation
import SwiftUI

/// Observable settings & modular configuration store with automatic JSON persistence
/// and live synchronization to `BrowserEngineProtocol`.
@MainActor
public final class SettingsStore: ObservableObject {
    public static let settingsFilename = "settings.json"
    public static let startPageFilename = "start_page.json"

    @Published public var settings: BrowserSettings {
        didSet {
            guard settings != oldValue else { return }
            persistSettings()
            syncEngineSettings(oldValue: oldValue, newValue: settings)
            if settings.colorScheme != oldValue.colorScheme {
                refreshAdaptiveBackgroundColorScheme()
            }
        }
    }

    @Published public var startPageConfig: StartPageConfig {
        didSet {
            guard startPageConfig != oldValue else { return }
            persistence.save(startPageConfig, to: Self.startPageFilename)
            refreshAdaptiveBackgroundColorScheme()
        }
    }

    /// Automatic foreground color scheme derived from the active Start Page wallpaper's cached luminance:
    /// `.dark` (white controls) for dark images (`lum < 0.52`), `.light` (black controls) for bright images (`lum >= 0.52`),
    /// or `nil` when no Start Page wallpaper is enabled (defer to system appearance).
    @Published public private(set) var adaptiveBackgroundColorScheme: ColorScheme? = nil

    /// Convenience flag indicating whether Start Page currently displays a custom or procedural wallpaper.
    @Published public private(set) var hasActiveStartPageWallpaper: Bool = false

    private let persistence: PersistenceManager
    private weak var engine: (any BrowserEngineProtocol)?

    public init(persistence: PersistenceManager = .shared) {
        self.persistence = persistence
        self.settings = persistence.load(BrowserSettings.self, from: Self.settingsFilename) ?? BrowserSettings()
        self.startPageConfig = persistence.load(StartPageConfig.self, from: Self.startPageFilename) ?? StartPageConfig()
        refreshAdaptiveBackgroundColorScheme()
    }

    /// Recomputes cached Start Page wallpaper luminance -> adaptive black/white control scheme (idempotent, zero churn).
    public func refreshAdaptiveBackgroundColorScheme(systemColorScheme: ColorScheme? = nil) {
        let resolvedSystem: ColorScheme = {
            if let systemColorScheme { return systemColorScheme }
            switch settings.colorScheme {
            case .dark: return .dark
            case .light: return .light
            case .system:
                let isDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark ? .dark : .light
            }
        }()

        let hasWallpaper = startPageConfig.showBackgroundImage && startPageConfig.backgroundPreset != .minimalSystem
        let nextScheme = StartPageBackgroundLuminance.adaptiveColorScheme(
            for: startPageConfig,
            systemColorScheme: resolvedSystem
        )

        if hasActiveStartPageWallpaper != hasWallpaper {
            hasActiveStartPageWallpaper = hasWallpaper
        }
        if adaptiveBackgroundColorScheme != nextScheme {
            adaptiveBackgroundColorScheme = nextScheme
        }
    }

    public func bind(engine: any BrowserEngineProtocol) {
        self.engine = engine
        applyAllToEngine(engine)
    }

    public func makeEngineConfiguration() -> BrowserEngineConfiguration {
        BrowserEngineConfiguration(
            profileDirectory: BrowserEngineConfiguration.defaultProfileDirectory,
            downloadsDirectory: settings.downloadsDirectoryURL,
            userAgent: settings.effectiveUserAgent,
            colorScheme: settings.colorScheme,
            injectOverlayScrollbars: settings.useMacOSOverlayScrollbars,
            blockTrackersAndAds: settings.blockTrackersAndAds,
            httpsOnlyMode: settings.httpsOnlyMode,
            extensionDirectories: settings.enabledExtensionDirectories,
            enableSmoothScrolling: settings.enableSmoothScrolling200Hz,
            enableHardwareGPU: settings.enableHardwareGPU
        )
    }

    public func applyAllToEngine(_ engine: any BrowserEngineProtocol) {
        engine.updateUserAgent(settings.effectiveUserAgent)
        engine.updateColorScheme(settings.colorScheme)
        engine.setOverlayScrollbarsEnabled(settings.useMacOSOverlayScrollbars)
        engine.setTrackerBlockingEnabled(settings.blockTrackersAndAds)
        engine.setHTTPSOnlyEnabled(settings.httpsOnlyMode)
        engine.setDownloadsDirectory(settings.downloadsDirectoryURL)
        engine.setExtensionDirectories(settings.enabledExtensionDirectories)
        applyAppAppearance()
    }

    public func applyAppAppearance() {
        switch settings.colorScheme {
        case .system:
            NSApp?.appearance = nil
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func persistSettings() {
        persistence.save(settings, to: Self.settingsFilename)
    }

    private func syncEngineSettings(oldValue: BrowserSettings, newValue: BrowserSettings) {
        if oldValue.colorScheme != newValue.colorScheme {
            applyAppAppearance()
            engine?.updateColorScheme(newValue.colorScheme)
        }
        if oldValue.effectiveUserAgent != newValue.effectiveUserAgent {
            engine?.updateUserAgent(newValue.effectiveUserAgent)
        }
        if oldValue.useMacOSOverlayScrollbars != newValue.useMacOSOverlayScrollbars {
            engine?.setOverlayScrollbarsEnabled(newValue.useMacOSOverlayScrollbars)
        }
        if oldValue.blockTrackersAndAds != newValue.blockTrackersAndAds {
            engine?.setTrackerBlockingEnabled(newValue.blockTrackersAndAds)
        }
        if oldValue.httpsOnlyMode != newValue.httpsOnlyMode {
            engine?.setHTTPSOnlyEnabled(newValue.httpsOnlyMode)
        }
        if oldValue.downloadsFolderPath != newValue.downloadsFolderPath {
            engine?.setDownloadsDirectory(newValue.downloadsDirectoryURL)
        }
        if oldValue.enabledExtensionDirectories != newValue.enabledExtensionDirectories {
            engine?.setExtensionDirectories(newValue.enabledExtensionDirectories)
        }
    }

    // MARK: - Modular Toolbar Customization Helpers

    public func resetToolbarToDefault() {
        settings.toolbarConfig = .safariDefault
    }

    public func addToolbarItem(_ kind: ToolbarItemKind, at index: Int? = nil) {
        if !kind.allowsMultipleInstances, settings.toolbarConfig.contains(kind) {
            return
        }
        let entry = ToolbarItemEntry(kind: kind)
        if let index, index >= 0, index <= settings.toolbarConfig.items.count {
            settings.toolbarConfig.items.insert(entry, at: index)
        } else if kind == .extensions,
                  let addrIdx = settings.toolbarConfig.items.firstIndex(where: { $0.kind == .addressBar })
        {
            // Place Extensions capsule to the left of the URL pill (matching native Safari 26)
            let insertIdx = (addrIdx > 0 && settings.toolbarConfig.items[addrIdx - 1].kind == .flexibleSpace) ? addrIdx - 1 : addrIdx
            settings.toolbarConfig.items.insert(entry, at: insertIdx)
        } else {
            settings.toolbarConfig.items.append(entry)
        }
    }

    public func removeToolbarItem(id: UUID) {
        guard let idx = settings.toolbarConfig.items.firstIndex(where: { $0.id == id }) else { return }
        if settings.toolbarConfig.items[idx].kind.isRequired { return }
        settings.toolbarConfig.items.remove(at: idx)
    }

    public func removeToolbarItem(kind: ToolbarItemKind) {
        guard !kind.isRequired else { return }
        if let idx = settings.toolbarConfig.items.lastIndex(where: { $0.kind == kind }) {
            settings.toolbarConfig.items.remove(at: idx)
        }
    }

    public func moveToolbarItem(from sourceIndex: Int, to destinationIndex: Int) {
        var items = settings.toolbarConfig.items
        guard items.indices.contains(sourceIndex) else { return }
        let clampedDest = max(0, min(items.count - 1, destinationIndex))
        guard sourceIndex != clampedDest else { return }
        let moved = items.remove(at: sourceIndex)
        items.insert(moved, at: clampedDest)
        settings.toolbarConfig.items = items
    }

    /// Inserts or repositions a toolbar item kind cleanly before `targetEntryId` (or at the end if `nil`).
    public func dropToolbarKind(_ kind: ToolbarItemKind, before targetEntryId: UUID?) {
        var items = settings.toolbarConfig.items
        if !kind.allowsMultipleInstances,
           let existingIdx = items.firstIndex(where: { $0.kind == kind })
        {
            let existing = items.remove(at: existingIdx)
            if let targetEntryId, let destIdx = items.firstIndex(where: { $0.id == targetEntryId }) {
                items.insert(existing, at: destIdx)
            } else {
                items.append(existing)
            }
            settings.toolbarConfig.items = items
            return
        }
        let newEntry = ToolbarItemEntry(kind: kind)
        if let targetEntryId, let destIdx = items.firstIndex(where: { $0.id == targetEntryId }) {
            items.insert(newEntry, at: destIdx)
        } else {
            items.append(newEntry)
        }
        settings.toolbarConfig.items = items
    }

    /// Moves an existing toolbar entry by ID before `targetEntryId` (or to the end if `nil`).
    public func moveToolbarItem(id sourceId: UUID, before targetEntryId: UUID?) {
        guard sourceId != targetEntryId else { return }
        var items = settings.toolbarConfig.items
        guard let sourceIdx = items.firstIndex(where: { $0.id == sourceId }) else { return }
        let moved = items.remove(at: sourceIdx)
        if let targetEntryId, let destIdx = items.firstIndex(where: { $0.id == targetEntryId }) {
            items.insert(moved, at: destIdx)
        } else {
            items.append(moved)
        }
        settings.toolbarConfig.items = items
    }

    // MARK: - Extensions Helpers

    @discardableResult
    public func addUnpackedExtension(at directoryURL: URL) -> BrowserExtensionInfo? {
        let path = directoryURL.path
        if let existing = settings.extensions.first(where: { $0.directoryPath == path }) {
            return existing
        }
        var name = directoryURL.lastPathComponent
        var version = "1.0"
        var description = "已解压 Chrome 扩展"

        let manifestURL = directoryURL.appendingPathComponent("manifest.json")
        if let data = try? Data(contentsOf: manifestURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            if let manifestName = json["name"] as? String, !manifestName.isEmpty, !manifestName.hasPrefix("__MSG_") {
                name = manifestName
            }
            if let manifestVersion = json["version"] as? String, !manifestVersion.isEmpty {
                version = manifestVersion
            }
            if let manifestDesc = json["description"] as? String, !manifestDesc.isEmpty, !manifestDesc.hasPrefix("__MSG_") {
                description = manifestDesc
            }
        }

        let info = BrowserExtensionInfo(
            id: UUID().uuidString,
            name: name,
            version: version,
            description: description,
            directoryPath: path,
            isEnabled: true,
            isLoaded: true
        )
        settings.extensions.append(info)
        return info
    }

    public func toggleExtension(id: String) {
        guard let idx = settings.extensions.firstIndex(where: { $0.id == id }) else { return }
        settings.extensions[idx].isEnabled.toggle()
    }

    public func removeExtension(id: String) {
        settings.extensions.removeAll { $0.id == id }
    }

    public func reloadExtensions() {
        engine?.setExtensionDirectories(settings.enabledExtensionDirectories)
        if let loaded = engine?.loadedExtensions(), !loaded.isEmpty {
            let loadedPaths = Set(loaded.map(\.directoryPath))
            for idx in settings.extensions.indices {
                settings.extensions[idx].isLoaded = settings.extensions[idx].isEnabled
                    && loadedPaths.contains(settings.extensions[idx].directoryPath)
            }
        }
    }

    // MARK: - Start Page Helpers

    public func moveStartPageSection(from sourceIndex: Int, to destinationIndex: Int) {
        var order = startPageConfig.sectionOrder
        guard order.indices.contains(sourceIndex) else { return }
        let clamped = max(0, min(order.count - 1, destinationIndex))
        guard sourceIndex != clamped else { return }
        let item = order.remove(at: sourceIndex)
        order.insert(item, at: clamped)
        startPageConfig.sectionOrder = order
    }
}
