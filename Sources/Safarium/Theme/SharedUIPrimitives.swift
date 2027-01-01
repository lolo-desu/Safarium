import AppKit
import SwiftUI

// MARK: - TrafficLightLayoutHelper

@MainActor
public enum TrafficLightLayoutHelper {
    private static var repositioningWindows = Set<ObjectIdentifier>()
    public static func isRepositioning(_ window: NSWindow) -> Bool { repositioningWindows.contains(ObjectIdentifier(window)) }

    public static func position(window: NSWindow, centerY: CGFloat = SafariMetrics.TrafficLights.centerY, leadingX: CGFloat = SafariMetrics.TrafficLights.closeX, stepX: CGFloat = SafariMetrics.TrafficLights.stepX, hidden: Bool = false) {
        let key = ObjectIdentifier(window)
        guard !repositioningWindows.contains(key) else { return }
        repositioningWindows.insert(key)
        defer { repositioningWindows.remove(key) }
        let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0, winH = window.frame.height
        for (idx, type) in ([.closeButton, .miniaturizeButton, .zoomButton] as [NSWindow.ButtonType]).enumerated() {
            guard let btn = window.standardWindowButton(type) else { continue }
            if hidden { if !btn.isHidden { btn.isHidden = true }; continue }
            if btn.isHidden { btn.isHidden = false }
            guard let sv = btn.superview else { continue }
            if sv.clipsToBounds { sv.clipsToBounds = false }; if sv.superview?.clipsToBounds == true { sv.superview?.clipsToBounds = false }
            let sz = btn.frame.size, cx = leadingX + CGFloat(idx) * stepX + hitHalf
            let local = sv.convert(NSRect(x: cx - sz.width / 2, y: (winH - centerY) - sz.height / 2, width: sz.width, height: sz.height), from: nil)
            if abs(btn.frame.origin.x - local.origin.x) > 0.5 || abs(btn.frame.origin.y - local.origin.y) > 0.5 { btn.setFrameOrigin(local.origin) }
        }
    }
}

// MARK: - CompactTabWidthMath (INV-015)

public struct CompactTabWidthLayout: Equatable, Sendable {
    public let trackWidth: CGFloat, innerWidth: CGFloat, needsScroll: Bool, activeAddressWidth: CGFloat, inactiveRegularWidth: CGFloat, isInactiveIconOnly: Bool, dividerCount: Int
}

public enum CompactTabWidthMath {
    public static func compute(availableSpan: CGFloat, estimatedWindowWidth: CGFloat, tabCount: Int, pinnedCount: Int, activeIsPinned: Bool, isFocused: Bool) -> CompactTabWidthLayout {
        let avail = max(0, availableSpan), n = max(0, tabCount)
        guard n > 0 else { return CompactTabWidthLayout(trackWidth: 0, innerWidth: 0, needsScroll: false, activeAddressWidth: 0, inactiveRegularWidth: 0, isInactiveIconOnly: false, dividerCount: 0) }
        let pinned = max(0, min(pinnedCount, n)), unpinned = n - pinned, effActivePinned = activeIsPinned && pinned > 0
        let inactiveCount = max(0, unpinned - (effActivePinned ? 0 : 1)), slots = inactiveCount + 1
        let edgePad = SafariMetrics.TabBar.compactTrackEdgeInset, pinnedTotal = CGFloat(pinned) * SafariMetrics.TabBar.pinnedTabWidth
        let dividerCount = (effActivePinned && unpinned > 0) ? max(0, n - 2) : max(0, n - 1), dividerTotal = CGFloat(dividerCount)
        let maxTrack: CGFloat = slots == 2 ? pinnedTotal + min(980, max(SafariMetrics.TabBar.compactTwoTabMaxTrackWidth, estimatedWindowWidth * 0.485)) : pinnedTotal + CGFloat(slots) * 490 + dividerTotal + edgePad * 2
        let trackWidth = min(avail, maxTrack), innerWidth = max(0, trackWidth - edgePad * 2), usable = max(0, innerWidth - pinnedTotal - dividerTotal), minReg: CGFloat = 44
        if innerWidth > 0 && pinnedTotal + min(220, max(160, usable * 0.28)) + CGFloat(inactiveCount) * minReg + dividerTotal > innerWidth {
            let unfocus = min(240, max(180, innerWidth * 0.36))
            return CompactTabWidthLayout(trackWidth: trackWidth, innerWidth: innerWidth, needsScroll: true, activeAddressWidth: isFocused ? max(unfocus, min(340, max(180, innerWidth * 0.46))) : unfocus, inactiveRegularWidth: 52, isInactiveIconOnly: true, dividerCount: dividerCount)
        }
        guard innerWidth > 0, usable > 0 else { return CompactTabWidthLayout(trackWidth: trackWidth, innerWidth: innerWidth, needsScroll: false, activeAddressWidth: 0, inactiveRegularWidth: 0, isInactiveIconOnly: true, dividerCount: dividerCount) }
        guard inactiveCount > 0 else { return CompactTabWidthLayout(trackWidth: trackWidth, innerWidth: innerWidth, needsScroll: false, activeAddressWidth: usable, inactiveRegularWidth: 0, isInactiveIconOnly: false, dividerCount: dividerCount) }
        let equalW = usable / CGFloat(slots), maxSafe = max(160, usable - CGFloat(inactiveCount) * minReg)
        let unfocusActive = (slots == 2 || equalW >= 280) ? min(maxSafe, max(140, equalW)) : min(maxSafe, max(140, min(280, usable * 0.42)))
        let activeW = (isFocused && unfocusActive < 340) ? min(340, max(unfocusActive, maxSafe)) : unfocusActive
        let inactiveW = max(0, (usable - activeW) / CGFloat(inactiveCount))
        return CompactTabWidthLayout(trackWidth: trackWidth, innerWidth: innerWidth, needsScroll: false, activeAddressWidth: activeW, inactiveRegularWidth: inactiveW, isInactiveIconOnly: inactiveW < 60, dividerCount: dividerCount)
    }
}

// MARK: - Shared Search, Sidebar & Settings Primitives

public struct CapsuleSearchField: View {
    public let placeholder: String
    @Binding public var text: String
    public let height: CGFloat, fontSize: CGFloat, iconSize: CGFloat, useGlass: Bool, glassTint: Color?, showsFocusRing: Bool
    public var onFocusChanged: ((Bool) -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @FocusState private var isFocused: Bool
    public init(_ placeholder: String, text: Binding<String>, height: CGFloat = 28, fontSize: CGFloat = 13, iconSize: CGFloat = 12.5, useGlass: Bool = false, glassTint: Color? = nil, showsFocusRing: Bool = false, onFocusChanged: ((Bool) -> Void)? = nil) {
        self.placeholder = placeholder; self._text = text; self.height = height; self.fontSize = fontSize; self.iconSize = iconSize; self.useGlass = useGlass; self.glassTint = glassTint; self.showsFocusRing = showsFocusRing; self.onFocusChanged = onFocusChanged
    }
    public var body: some View {
        let field = HStack(spacing: useGlass ? 4 : 6) {
            Image(systemName: SafariSymbols.search).font(.system(size: iconSize)).foregroundStyle(SafariColors.secondaryText)
            TextField(placeholder, text: $text).textFieldStyle(.plain).font(.system(size: fontSize)).focused($isFocused)
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(SafariColors.tertiaryText) }.buttonStyle(.plain) }
        }.padding(.horizontal, 10).frame(height: height).onChange(of: isFocused) { _, f in onFocusChanged?(f) }
        if useGlass {
            field.safariGlass(.activeCapsule, in: Capsule(), tint: glassTint, interactive: !isFocused)
                .overlay { if showsFocusRing && isFocused && controlActiveState != .inactive { Capsule().strokeBorder(SafariColors.focusRing, lineWidth: SafariMetrics.Toolbar.focusRingWidth).padding(-SafariMetrics.Toolbar.focusRingWidth) } }
        } else {
            field.background(Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.075)))
        }
    }
}

public struct CircularHeaderButton: View {
    public let systemImage: String, symbolSize: CGFloat, weight: Font.Weight, size: CGFloat, isEnabled: Bool, action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    public init(_ systemImage: String, symbolSize: CGFloat = 12, weight: Font.Weight = .semibold, size: CGFloat = 28, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.systemImage = systemImage; self.symbolSize = symbolSize; self.weight = weight; self.size = size; self.isEnabled = isEnabled; self.action = action
    }
    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: symbolSize, weight: weight))
                .foregroundStyle(Color.primary.opacity(isEnabled ? (controlActiveState == .inactive ? 0.42 : 0.78) : 0.35))
                .frame(width: size, height: size).background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065))).contentShape(Circle())
        }.buttonStyle(.plain).disabled(!isEnabled)
    }
}

public struct HoverActionRow<Content: View>: View {
    public let cornerRadius: CGFloat, horizontalPadding: CGFloat, height: CGFloat?, isSelected: Bool, selectedFill: Color?, hoverFill: Color?, action: (() -> Void)?
    @ViewBuilder public let content: () -> Content
    @State private var isHovered = false
    public init(cornerRadius: CGFloat = SafariMetrics.Sidebar.rowCornerRadius, horizontalPadding: CGFloat = SafariMetrics.Sidebar.rowHorizontalPadding, height: CGFloat? = nil, isSelected: Bool = false, selectedFill: Color? = nil, hoverFill: Color? = nil, action: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.cornerRadius = cornerRadius; self.horizontalPadding = horizontalPadding; self.height = height; self.isSelected = isSelected; self.selectedFill = selectedFill; self.hoverFill = hoverFill; self.action = action; self.content = content
    }
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let row = content().padding(.horizontal, horizontalPadding).frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading).contentShape(shape)
            .background(shape.fill(isSelected ? (selectedFill ?? SafariColors.sidebarSelectedRow) : (isHovered ? (hoverFill ?? SafariColors.capsuleHoverBackground) : .clear)))
            .animation(SafariAnimation.hover, value: isHovered).onHover { if isHovered != $0 { isHovered = $0 } }
        if let action { Button(action: action) { row }.buttonStyle(.plain) } else { row }
    }
}

public struct SidebarListEmptyState: View {
    public let systemImage: String, title: String, subtitle: String?, iconSize: CGFloat, topPadding: CGFloat
    public init(systemImage: String, title: String, subtitle: String? = nil, iconSize: CGFloat = 24, topPadding: CGFloat = 36) {
        self.systemImage = systemImage; self.title = title; self.subtitle = subtitle; self.iconSize = iconSize; self.topPadding = topPadding
    }
    public var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.system(size: iconSize)).foregroundStyle(SafariColors.tertiaryText)
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(SafariColors.secondaryText)
            if let subtitle { Text(subtitle).font(.system(size: 11)).foregroundStyle(SafariColors.tertiaryText).multilineTextAlignment(.center).padding(.horizontal, 16) }
        }.frame(maxWidth: .infinity).padding(.top, topPadding)
    }
}

public struct SafariSettingRow<Content: View>: View {
    public let label: String, labelWidth: CGFloat, columnGap: CGFloat, alignment: VerticalAlignment
    @ViewBuilder public let content: () -> Content
    public init(_ label: String, labelWidth: CGFloat = 356, columnGap: CGFloat = 10, alignment: VerticalAlignment = .firstTextBaseline, @ViewBuilder content: @escaping () -> Content) {
        self.label = label; self.labelWidth = labelWidth; self.columnGap = columnGap; self.alignment = alignment; self.content = content
    }
    public var body: some View {
        HStack(alignment: alignment, spacing: columnGap) {
            Text(label.isEmpty ? "" : "\(label)：").font(SafariTypography.settingsLabel).foregroundStyle(SafariColors.primaryText).frame(width: labelWidth, alignment: .trailing)
            VStack(alignment: .leading, spacing: 8) { content() }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

public struct SafariSettingsCard<Content: View>: View {
    public let cornerRadius: CGFloat, padding: CGFloat
    @ViewBuilder public let content: () -> Content
    public init(cornerRadius: CGFloat = 0, padding: CGFloat = 0, @ViewBuilder content: @escaping () -> Content) { self.cornerRadius = cornerRadius; self.padding = padding; self.content = content }
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }.padding(padding).background(Color(nsColor: .windowBackgroundColor))
            .overlay { if cornerRadius > 0 { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(SafariColors.divider, lineWidth: 1) } else { Rectangle().strokeBorder(SafariColors.divider, lineWidth: 1) } }
    }
}

public struct SafariPopUpOption<ID: Hashable> {
    public let id: ID?, title: String, icon: NSImage?
    public static func item(_ id: ID, _ title: String, icon: NSImage? = nil) -> Self { Self(id: id, title: title, icon: icon) }
    public static var separator: Self { Self(id: nil, title: "", icon: nil) }
}

public struct SafariPopUpButton<ID: Hashable>: NSViewRepresentable {
    public let options: [SafariPopUpOption<ID>], selectedID: ID, isEnabled: Bool, onSelect: (ID) -> Void
    public init(options: [SafariPopUpOption<ID>], selectedID: ID, isEnabled: Bool = true, onSelect: @escaping (ID) -> Void) { self.options = options; self.selectedID = selectedID; self.isEnabled = isEnabled; self.onSelect = onSelect }
    public func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }
    private static func sig(_ opts: [SafariPopUpOption<ID>]) -> [String] { opts.map { o in o.id.map { "\($0.hashValue)|\(o.title)|\(o.icon != nil)" } ?? "__S__" } }
    public func makeNSView(context: Context) -> NSPopUpButton {
        let b = NSPopUpButton(frame: .zero, pullsDown: false); b.controlSize = .regular; b.font = .systemFont(ofSize: 13)
        b.setContentHuggingPriority(.defaultLow, for: .horizontal); b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        b.target = context.coordinator; b.action = #selector(Coordinator.changed(_:)); rebuild(b, context.coordinator); return b
    }
    public func updateNSView(_ nsView: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = onSelect; if nsView.isEnabled != isEnabled { nsView.isEnabled = isEnabled }
        let s = Self.sig(options)
        if context.coordinator.sig != s { rebuild(nsView, context.coordinator, sig: s) } else if let i = context.coordinator.idxByID[selectedID], nsView.indexOfSelectedItem != i { nsView.selectItem(at: i) }
    }
    private func rebuild(_ btn: NSPopUpButton, _ c: Coordinator, sig: [String]? = nil) {
        let menu = NSMenu(); var ids: [Int: ID] = [:], idxs: [ID: Int] = [:], sel = -1
        for o in options {
            if let id = o.id {
                let i = menu.items.count, item = NSMenuItem(title: o.title, action: nil, keyEquivalent: "")
                if let icon = o.icon { icon.size = NSSize(width: 16, height: 16); item.image = icon }
                menu.addItem(item); ids[i] = id; idxs[id] = i; if id == selectedID { sel = i }
            } else { menu.addItem(.separator()) }
        }
        c.idByIdx = ids; c.idxByID = idxs; c.sig = sig ?? Self.sig(options); btn.menu = menu; if sel >= 0 { btn.selectItem(at: sel) }
    }
    @MainActor public final class Coordinator: NSObject {
        var onSelect: (ID) -> Void, idByIdx: [Int: ID] = [:], idxByID: [ID: Int] = [:], sig: [String] = []
        init(onSelect: @escaping (ID) -> Void) { self.onSelect = onSelect }
        @objc func changed(_ sender: NSPopUpButton) { if let id = idByIdx[sender.indexOfSelectedItem] { onSelect(id) } }
    }
}

public struct SafariPopUpRow<ID: Hashable>: View {
    public let label: String, labelWidth: CGFloat, controlWidth: CGFloat, options: [SafariPopUpOption<ID>], selection: ID, isEnabled: Bool, onSelect: (ID) -> Void
    public init(_ label: String, labelWidth: CGFloat = 356, controlWidth: CGFloat = 202, options: [SafariPopUpOption<ID>], selection: ID, isEnabled: Bool = true, onSelect: @escaping (ID) -> Void) {
        self.label = label; self.labelWidth = labelWidth; self.controlWidth = controlWidth; self.options = options; self.selection = selection; self.isEnabled = isEnabled; self.onSelect = onSelect
    }
    public init(_ label: String, labelWidth: CGFloat = 356, controlWidth: CGFloat = 202, items: [(id: ID, title: String)], selection: Binding<ID>, isEnabled: Bool = true) {
        self.init(label, labelWidth: labelWidth, controlWidth: controlWidth, options: items.map { .item($0.id, $0.title) }, selection: selection.wrappedValue, isEnabled: isEnabled) { selection.wrappedValue = $0 }
    }
    public var body: some View { SafariSettingRow(label, labelWidth: labelWidth, alignment: .center) { SafariPopUpButton(options: options, selectedID: selection, isEnabled: isEnabled, onSelect: onSelect).frame(width: controlWidth, height: 24) } }
}
