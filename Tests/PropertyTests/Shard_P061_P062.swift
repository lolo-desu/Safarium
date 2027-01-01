import AppKit
import Foundation

// MARK: - Private Helpers for BUG-061 (P061)

private enum P061Operation {
    case add(kind: ToolbarItemKind, index: Int?)
    case removeById(targetIndex: Int)
    case removeByKind(kind: ToolbarItemKind)
    case moveByIndex(from: Int, to: Int)
    case moveById(sourceIndex: Int, beforeIndex: Int?)
    case dropKind(kind: ToolbarItemKind, beforeIndex: Int?)
    case resetToDefault
}

@MainActor
private final class PreFixToolbarModel_P061 {
    var items: [ToolbarItemEntry]

    init(items: [ToolbarItemEntry] = ToolbarConfig.defaultEntries) {
        self.items = items
    }

    /// Pre-fix (`c770b93~1`) already guarded `isRequired` in `removeToolbarItem`,
    /// but lacked `dropToolbarKind` deduplication/repositioning.
    func removeToolbarItem(kind: ToolbarItemKind) {
        guard !kind.isRequired else { return }
        if let idx = items.lastIndex(where: { $0.kind == kind }) {
            items.remove(at: idx)
        }
    }

    /// Pre-fix (`c770b93~1`) lacked `dropToolbarKind` deduplication/repositioning,
    /// inserting duplicate single-instance entries instead of moving the existing one.
    func dropToolbarKindNonIdempotent(_ kind: ToolbarItemKind, before targetEntryId: UUID?) {
        let entry = ToolbarItemEntry(kind: kind)
        if let targetEntryId, let dst = items.firstIndex(where: { $0.id == targetEntryId }) {
            items.insert(entry, at: dst)
        } else {
            items.append(entry)
        }
    }
}

@MainActor
private func makeIsolatedSettingsStore_P061() -> (store: SettingsStore, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p061_\(UUID().uuidString)", isDirectory: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let store = SettingsStore(persistence: persistence)
    return (store, persistence, tempDir)
}

private func verifyToolbarInvariants_P061(_ items: [ToolbarItemEntry], context: String) throws {
    let addressBars = items.filter { $0.kind == .addressBar }
    try ptkAssert(
        addressBars.count == 1,
        "\(context): .addressBar count must always equal 1, got \(addressBars.count)"
    )

    var seenSingleInstance = Set<ToolbarItemKind>()
    var seenIDs = Set<UUID>()
    for entry in items {
        try ptkAssert(
            seenIDs.insert(entry.id).inserted,
            "\(context): duplicate ToolbarItemEntry.id \(entry.id)"
        )
        if !entry.kind.allowsMultipleInstances {
            try ptkAssert(
                seenSingleInstance.insert(entry.kind).inserted,
                "\(context): duplicate non-multi-instance item \(entry.kind.rawValue)"
            )
        }
    }
}

private func pickToolbarOp_P061(prng: inout SplitMix64, currentItems: [ToolbarItemEntry], step: Int) -> P061Operation {
    // Guarantee edge cases are exercised early in every trial.
    if step == 0 {
        return .removeByKind(kind: .addressBar)
    }
    if step == 1, let addrIdx = currentItems.firstIndex(where: { $0.kind == .addressBar }) {
        return .removeById(targetIndex: addrIdx)
    }
    if step == 2 {
        return .dropKind(kind: .extensions, beforeIndex: currentItems.indices.randomElement(using: &prng))
    }

    let choice = prng.nextInt(in: 0...99)
    switch choice {
    case 0..<18:
        let kind = prng.pick(from: ToolbarItemKind.allCases)
        let useExplicitIndex = prng.nextBool(probability: 0.6)
        let idx: Int? = useExplicitIndex ? prng.nextInt(in: -1...(currentItems.count + 1)) : nil
        return .add(kind: kind, index: idx)

    case 18..<32:
        if currentItems.isEmpty { return .resetToDefault }
        let idx = prng.nextBool(probability: 0.25)
            ? (currentItems.firstIndex(where: { $0.kind == .addressBar }) ?? 0)
            : prng.nextInt(in: 0..<currentItems.count)
        return .removeById(targetIndex: idx)

    case 32..<44:
        let kind = prng.nextBool(probability: 0.25) ? .addressBar : prng.pick(from: ToolbarItemKind.allCases)
        return .removeByKind(kind: kind)

    case 44..<62:
        if currentItems.isEmpty { return .resetToDefault }
        let src = prng.nextInt(in: 0..<currentItems.count)
        let dst = prng.nextInt(in: -1...(currentItems.count + 1))
        return .moveByIndex(from: src, to: dst)

    case 62..<80:
        if currentItems.isEmpty { return .resetToDefault }
        let src = prng.nextInt(in: 0..<currentItems.count)
        let beforeIdx: Int? = prng.nextBool(probability: 0.25) ? nil : prng.nextInt(in: 0..<currentItems.count)
        return .moveById(sourceIndex: src, beforeIndex: beforeIdx)

    case 80..<95:
        let kind = prng.pick(from: ToolbarItemKind.allCases)
        let beforeIdx: Int? = (currentItems.isEmpty || prng.nextBool(probability: 0.25))
            ? nil
            : prng.nextInt(in: 0..<currentItems.count)
        return .dropKind(kind: kind, beforeIndex: beforeIdx)

    default:
        return .resetToDefault
    }
}

// MARK: - Private Helpers for BUG-062 (P062)

private let p062ManageExtensionsTag = 0x53414645
private let p062ManageExtensionsTitles: Set<String> = ["管理扩展...", "管理扩展…", "Manage Extensions..."]

private struct P062MenuSetup {
    let mainMenu: NSMenu
    let appSubmenu: NSMenu
    let hadSettingsSeparatorComma: Bool
    let settingsCommaIndex: Int?
    let preSeededTitle: String?
    let initialCount: Int
}

private func makeSafariumAppMenu_P062(prng: inout SplitMix64, trial: Int, allowPreSeeded: Bool = true) -> P062MenuSetup {
    let mainMenu = NSMenu(title: "MainMenu")
    let appMenuItem = NSMenuItem(title: "Safarium", action: nil, keyEquivalent: "")
    let appSubmenu = NSMenu(title: "Safarium")

    appSubmenu.addItem(NSMenuItem(title: "关于 Safarium", action: nil, keyEquivalent: ""))

    let includeCommaSettings = (trial % 4 != 3)
    var commaIdx: Int?
    if includeCommaSettings {
        if prng.nextBool() {
            appSubmenu.addItem(.separator())
        }
        commaIdx = appSubmenu.items.count
        appSubmenu.addItem(NSMenuItem(title: "设置…", action: nil, keyEquivalent: ","))
    }

    var preSeeded: String?
    if allowPreSeeded && (trial % 3 == 1 || (trial >= 3 && prng.nextBool(probability: 0.3))) {
        let title = prng.pick(from: ["管理扩展...", "管理扩展…", "Manage Extensions..."])
        preSeeded = title
        let preItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let insertAt = commaIdx.map { $0 + 1 } ?? min(2, appSubmenu.items.count)
        appSubmenu.insertItem(preItem, at: insertAt)
    }

    if prng.nextBool() {
        appSubmenu.addItem(.separator())
    }
    appSubmenu.addItem(NSMenuItem(title: "隐藏 Safarium", action: nil, keyEquivalent: "h"))
    appSubmenu.addItem(NSMenuItem(title: "退出 Safarium", action: nil, keyEquivalent: "q"))

    appMenuItem.submenu = appSubmenu
    mainMenu.addItem(appMenuItem)

    return P062MenuSetup(
        mainMenu: mainMenu,
        appSubmenu: appSubmenu,
        hadSettingsSeparatorComma: includeCommaSettings,
        settingsCommaIndex: commaIdx,
        preSeededTitle: preSeeded,
        initialCount: appSubmenu.items.count
    )
}

private func manageExtensionsItems_P062(in submenu: NSMenu) -> [NSMenuItem] {
    submenu.items.filter { p062ManageExtensionsTitles.contains($0.title) }
}

/// Models `<commit>~1` `SafariumNativeUIController.onBrowserCreated`, which had no
/// `installManageExtensionsMenuItemIfNeeded()` call at all, leaving 0 extension-management
/// items in the Safarium app menu.
private func preFixOnBrowserCreatedMenuNoOp_P062(mainMenu _: NSMenu?) {
    // Intentionally empty: `c770b93~1` did not inject "管理扩展..." into NSApp.mainMenu.
}

// MARK: - Shard_P061_P062

@MainActor
public final class Shard_P061_P062: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP061(into: registry)
        registerP062(into: registry)
    }

    // MARK: - BUG-061 (P061): Interactive drag-and-drop CustomizeToolbar invariants

    private static func registerP061(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-061",
            propId: "P061",
            title: "Interactive drag-and-drop CustomizeToolbar invariants",
            commit: "c770b93",
            head: { prng, trial in
                let env = makeIsolatedSettingsStore_P061()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let store = env.store
                store.resetToolbarToDefault()
                try verifyToolbarInvariants_P061(store.settings.toolbarConfig.items, context: "trial=\(trial) initial")

                // Verify kind metadata invariants relied upon by CustomizeToolbarSheet & SettingsStore
                try ptkAssert(ToolbarItemKind.addressBar.isRequired, ".addressBar must be marked isRequired")
                try ptkAssert(!ToolbarItemKind.addressBar.allowsMultipleInstances, ".addressBar must disallow multiple instances")
                try ptkAssert(
                    ToolbarItemKind.space.allowsMultipleInstances && ToolbarItemKind.flexibleSpace.allowsMultipleInstances,
                    ".space and .flexibleSpace must allow multiple instances"
                )

                let opCount = prng.nextInt(in: 24...48)
                for step in 0..<opCount {
                    let before = store.settings.toolbarConfig.items
                    let op = pickToolbarOp_P061(prng: &prng, currentItems: before, step: step)

                    switch op {
                    case let .add(kind, index):
                        store.addToolbarItem(kind, at: index)
                        let after = store.settings.toolbarConfig.items
                        let alreadyPresent = !kind.allowsMultipleInstances && before.contains(where: { $0.kind == kind })
                        if alreadyPresent {
                            try ptkAssert(
                                after == before,
                                "addToolbarItem(\(kind.rawValue)) must be a no-op when single-instance item already exists"
                            )
                        } else if let idx = index, idx >= 0, idx <= before.count {
                            try ptkAssert(
                                after.count == before.count + 1 && after[idx].kind == kind,
                                "addToolbarItem(\(kind.rawValue), at: \(idx)) must insert at exact index \(idx)"
                            )
                        } else if kind == .extensions, let addrIdx = before.firstIndex(where: { $0.kind == .addressBar }) {
                            let expectedIdx = (addrIdx > 0 && before[addrIdx - 1].kind == .flexibleSpace) ? (addrIdx - 1) : addrIdx
                            try ptkAssert(
                                after.count == before.count + 1 && after[expectedIdx].kind == .extensions,
                                "addToolbarItem(.extensions, at: nil) must insert at \(expectedIdx) before .addressBar"
                            )
                        } else {
                            try ptkAssert(
                                after.count == before.count + 1 && after.last?.kind == kind,
                                "addToolbarItem(\(kind.rawValue)) must append to end"
                            )
                        }

                    case let .removeById(targetIndex):
                        let target = before[targetIndex]
                        store.removeToolbarItem(id: target.id)
                        let after = store.settings.toolbarConfig.items
                        if target.kind.isRequired {
                            try ptkAssert(after == before, "removeToolbarItem(id:) must never remove required .addressBar")
                        } else {
                            try ptkAssert(
                                after.count == before.count - 1 && !after.contains(where: { $0.id == target.id }),
                                "removeToolbarItem(id:) must remove non-required entry \(target.kind.rawValue)"
                            )
                        }

                    case let .removeByKind(kind):
                        store.removeToolbarItem(kind: kind)
                        let after = store.settings.toolbarConfig.items
                        if kind.isRequired {
                            try ptkAssert(after == before, "removeToolbarItem(kind: .addressBar) must be ignored")
                        } else if let lastIdx = before.lastIndex(where: { $0.kind == kind }) {
                            let removedId = before[lastIdx].id
                            try ptkAssert(
                                after.count == before.count - 1 && !after.contains(where: { $0.id == removedId }),
                                "removeToolbarItem(kind: \(kind.rawValue)) must remove its last matching entry"
                            )
                        } else {
                            try ptkAssert(after == before, "removeToolbarItem(kind:) for absent kind must be a no-op")
                        }

                    case let .moveByIndex(from, to):
                        store.moveToolbarItem(from: from, to: to)
                        let after = store.settings.toolbarConfig.items
                        try ptkAssert(
                            Set(after.map(\.id)) == Set(before.map(\.id)) && after.count == before.count,
                            "moveToolbarItem(from:to:) must preserve exact multiset of item IDs"
                        )
                        if before.indices.contains(from) {
                            let clamped = max(0, min(before.count - 1, to))
                            try ptkAssert(
                                after[clamped].id == before[from].id,
                                "moveToolbarItem(from: \(from), to: \(to)) must place moved item at index \(clamped)"
                            )
                        }

                    case let .moveById(sourceIndex, beforeIndex):
                        let srcId = before[sourceIndex].id
                        let targetId = beforeIndex.map { before[$0].id }
                        store.moveToolbarItem(id: srcId, before: targetId)
                        let after = store.settings.toolbarConfig.items
                        try ptkAssert(
                            Set(after.map(\.id)) == Set(before.map(\.id)) && after.count == before.count,
                            "moveToolbarItem(id:before:) must preserve exact multiset of item IDs"
                        )
                        if srcId == targetId {
                            try ptkAssert(after == before, "moveToolbarItem(id:before:) with same source and target must be a no-op")
                        } else if let dstId = targetId, let dstIdx = after.firstIndex(where: { $0.id == dstId }),
                                  let movedIdx = after.firstIndex(where: { $0.id == srcId }) {
                            try ptkAssert(
                                movedIdx + 1 == dstIdx,
                                "moveToolbarItem(id:before:) must place source immediately before target (got \(movedIdx) vs \(dstIdx))"
                            )
                        } else {
                            try ptkAssert(
                                after.last?.id == srcId,
                                "moveToolbarItem(id:before: nil) must place source at the end"
                            )
                        }

                    case let .dropKind(kind, beforeIndex):
                        let targetId = beforeIndex.map { before[$0].id }
                        let existingSingle = !kind.allowsMultipleInstances
                            ? before.first(where: { $0.kind == kind })
                            : nil
                        let beforeIds = Set(before.map(\.id))

                        store.dropToolbarKind(kind, before: targetId)
                        let after = store.settings.toolbarConfig.items

                        let droppedEntry: ToolbarItemEntry? = existingSingle.flatMap { ex in
                            after.first(where: { $0.id == ex.id })
                        } ?? after.first(where: { !beforeIds.contains($0.id) })

                        guard let placed = droppedEntry, let placedIdx = after.firstIndex(where: { $0.id == placed.id }) else {
                            try ptkFail("dropToolbarKind(\(kind.rawValue)) failed to place entry into toolbar")
                        }
                        try ptkAssert(placed.kind == kind, "Dropped entry kind mismatch")

                        if let dstId = targetId, dstId != placed.id,
                           let dstIdx = after.firstIndex(where: { $0.id == dstId }) {
                            try ptkAssert(
                                placedIdx + 1 == dstIdx,
                                "dropToolbarKind(\(kind.rawValue)) must land immediately before target (got \(placedIdx) vs \(dstIdx))"
                            )
                        } else {
                            try ptkAssert(
                                placedIdx == after.count - 1,
                                "dropToolbarKind(\(kind.rawValue)) with nil/self target must land at end (\(after.count - 1)), got \(placedIdx)"
                            )
                        }

                    case .resetToDefault:
                        store.resetToolbarToDefault()
                        let expectedDefault = ToolbarConfig.safariDefault
                        try ptkAssert(
                            store.settings.toolbarConfig.items.map(\.kind) == expectedDefault.items.map(\.kind)
                                && store.settings.toolbarConfig.showIconLabels == expectedDefault.showIconLabels,
                            "resetToolbarToDefault() must restore .safariDefault kinds and showIconLabels"
                        )
                    }

                    try verifyToolbarInvariants_P061(
                        store.settings.toolbarConfig.items,
                        context: "trial=\(trial) step=\(step)"
                    )
                }
            },
            prefix: { prng, trial in
                // Pre-fix (`c770b93~1`): `removeToolbarItem` already guarded `isRequired`,
                // but missing `dropToolbarKind` deduplication allowed duplicate single-instance items.
                let preFix = PreFixToolbarModel_P061()
                preFix.removeToolbarItem(kind: .addressBar)
                let kindToDrop = prng.pick(from: ToolbarItemKind.allCases.filter { !$0.allowsMultipleInstances && $0 != .addressBar })
                preFix.dropToolbarKindNonIdempotent(kindToDrop, before: nil)
                preFix.dropToolbarKindNonIdempotent(kindToDrop, before: preFix.items.first?.id)
                try verifyToolbarInvariants_P061(preFix.items, context: "prefix trial=\(trial)")
            }
        )
    }

    // MARK: - BUG-062 (P062): "管理扩展..." menu injection idempotency

    private static func registerP062(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-062",
            propId: "P062",
            title: "\"管理扩展...\" menu injection idempotency",
            commit: "c770b93",
            trials: 25,
            head: { prng, trial in
                _ = NSApplication.shared
                let originalMainMenu = NSApp.mainMenu
                let originalAppearance = NSApp.appearance
                defer {
                    NSApp.mainMenu = originalMainMenu
                    NSApp.appearance = originalAppearance
                }

                let setup = makeSafariumAppMenu_P062(prng: &prng, trial: trial)
                NSApp.mainMenu = setup.mainMenu

                #if SAFARIUM_NATIVE_FRAMEWORK
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 1024, height: 700),
                    styleMask: [.titled, .closable, .miniaturizable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                window.isReleasedWhenClosed = false

                var hostAPI = SafariumHostAPI()
                hostAPI.abi_version = SAFARIUM_ABI_VERSION
                hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
                var uiAPI = SafariumUIAPI()

                let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
                try ptkAssert(ok, "SafariumUIEntryPoint returned false")

                var activeBrowserIds: [SafariumBrowserId] = []
                var session1Active = true
                defer {
                    if session1Active {
                        for bId in activeBrowserIds {
                            uiAPI.on_browser_closing?(uiAPI.user_data, bId)
                        }
                        uiAPI.on_shutdown?(uiAPI.user_data)
                    }
                }

                let repeatCount = prng.nextInt(in: 2...5)
                for i in 1...repeatCount {
                    let browserId = SafariumBrowserId(i)
                    let isPrivate = prng.nextBool()
                    uiAPI.on_browser_created?(
                        uiAPI.user_data,
                        browserId,
                        Unmanaged.passUnretained(window).toOpaque(),
                        isPrivate
                    )
                    activeBrowserIds.append(browserId)

                    let found = manageExtensionsItems_P062(in: setup.appSubmenu)
                    try ptkAssert(
                        found.count == 1,
                        "After on_browser_created #\(i), expected exactly 1 manage-extensions menu item, got \(found.count)"
                    )

                    if setup.preSeededTitle == nil {
                        let injected = found[0]
                        try ptkAssert(
                            injected.tag == p062ManageExtensionsTag,
                            "Injected menu item tag mismatch: expected \(p062ManageExtensionsTag), got \(injected.tag)"
                        )
                        try ptkAssert(
                            injected.target != nil && injected.action != nil,
                            "Injected \"管理扩展...\" item must have target and action wired"
                        )
                        let expectedIdx = setup.settingsCommaIndex.map { $0 + 1 } ?? min(2, setup.initialCount)
                        let actualIdx = setup.appSubmenu.items.firstIndex(of: injected)
                        try ptkAssert(
                            actualIdx == expectedIdx,
                            "Injected \"管理扩展...\" item expected at index \(expectedIdx), got \(String(describing: actualIdx))"
                        )
                    }
                }

                // Close one browser and open a new one to confirm idempotency across window lifecycles.
                if let firstId = activeBrowserIds.first {
                    uiAPI.on_browser_closing?(uiAPI.user_data, firstId)
                    activeBrowserIds.removeFirst()
                    uiAPI.on_browser_created?(
                        uiAPI.user_data,
                        firstId,
                        Unmanaged.passUnretained(window).toOpaque(),
                        false
                    )
                    activeBrowserIds.append(firstId)
                    let foundAfterReopen = manageExtensionsItems_P062(in: setup.appSubmenu)
                    try ptkAssert(
                        foundAfterReopen.count == 1,
                        "Re-opening browser duplicated manage-extensions menu item (count=\(foundAfterReopen.count))"
                    )
                }

                // Re-initialize SafariumUIEntryPoint on the same populated NSMenu to verify cross-session idempotency.
                for bId in activeBrowserIds {
                    uiAPI.on_browser_closing?(uiAPI.user_data, bId)
                }
                activeBrowserIds.removeAll()
                session1Active = false
                uiAPI.on_shutdown?(uiAPI.user_data)

                var uiAPI2 = SafariumUIAPI()
                let ok2 = SafariumUIEntryPoint(&hostAPI, &uiAPI2)
                try ptkAssert(ok2, "Second SafariumUIEntryPoint returned false")
                defer {
                    uiAPI2.on_browser_closing?(uiAPI2.user_data, 99)
                    uiAPI2.on_shutdown?(uiAPI2.user_data)
                }
                uiAPI2.on_browser_created?(
                    uiAPI2.user_data,
                    99,
                    Unmanaged.passUnretained(window).toOpaque(),
                    false
                )
                let foundSecondSession = manageExtensionsItems_P062(in: setup.appSubmenu)
                try ptkAssert(
                    foundSecondSession.count == 1,
                    "Second controller session duplicated manage-extensions menu item (count=\(foundSecondSession.count))"
                )
                #else
                let repeatCount = prng.nextInt(in: 2...5)
                for _ in 0..<repeatCount {
                    if setup.appSubmenu.item(withTag: p062ManageExtensionsTag) == nil,
                       !setup.appSubmenu.items.contains(where: { p062ManageExtensionsTitles.contains($0.title) }) {
                        let item = NSMenuItem(title: "管理扩展...", action: nil, keyEquivalent: "")
                        item.tag = p062ManageExtensionsTag
                        let idx = setup.appSubmenu.items.firstIndex(where: { $0.keyEquivalent == "," }).map { $0 + 1 } ?? min(2, setup.appSubmenu.items.count)
                        setup.appSubmenu.insertItem(item, at: idx)
                    }
                    let found = manageExtensionsItems_P062(in: setup.appSubmenu)
                    try ptkAssert(found.count == 1, "Expected exactly 1 manage-extensions menu item, got \(found.count)")
                }
                #endif
            },
            prefix: { prng, trial in
                _ = NSApplication.shared
                let originalMainMenu = NSApp.mainMenu
                defer { NSApp.mainMenu = originalMainMenu }

                let setup = makeSafariumAppMenu_P062(prng: &prng, trial: trial, allowPreSeeded: false)
                NSApp.mainMenu = setup.mainMenu

                // Pre-fix (`c770b93~1`): `onBrowserCreated` did not inject "管理扩展...", leaving 0 extension-management items.
                let repeatCount = prng.nextInt(in: 1...4)
                for _ in 0..<repeatCount {
                    preFixOnBrowserCreatedMenuNoOp_P062(mainMenu: NSApp.mainMenu)
                }

                let found = manageExtensionsItems_P062(in: setup.appSubmenu)
                try ptkAssert(
                    found.count == 1,
                    "BUG-062 pre-fix: c770b93~1 onBrowserCreated left \(found.count) \"管理扩展...\" items in Safarium app menu"
                )
            }
        )
    }
}
