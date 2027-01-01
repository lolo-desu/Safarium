import SwiftUI
import UniformTypeIdentifiers

public struct StartPageCustomizePopover: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @ObservedObject var settingsStore: SettingsStore
    @State private var draggedSection: StartPageSectionKind?
    public init(settingsStore: SettingsStore) { self.settingsStore = settingsStore }
    private var iconForeground: Color { controlActiveState == .inactive ? Color.primary.opacity(0.58) : .primary }
    private static let orderedWallpaperPresets: [StartPageBackgroundPreset] = [.customImage] + StartPageBackgroundPreset.allCases.filter { $0 != .customImage && $0 != .minimalSystem }
    private static let sectionSymbols: [StartPageSectionKind: String] = [
        .favorites: "star", .frequentlyVisited: "clock", .privacyReport: "shield.lefthalf.filled", .readingList: "eyeglasses", .recentlyClosed: "square.on.square"
    ]

    private var showBackgroundImageBinding: Binding<Bool> {
        Binding(get: { settingsStore.startPageConfig.showBackgroundImage }, set: { enabled in
            withAnimation(SafariAnimation.hover) {
                settingsStore.startPageConfig.showBackgroundImage = enabled
                if enabled && settingsStore.startPageConfig.backgroundPreset == .minimalSystem { settingsStore.startPageConfig.backgroundPreset = .tahoeGlass }
            }
        })
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $settingsStore.startPageConfig.useSameConfigAcrossWindows) {
                Text("在所有设备上使用起始页").font(.system(size: 12.5)).foregroundStyle(SafariColors.primaryText)
            }.toggleStyle(.checkbox).frame(height: 22, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                Text("拖移以重新排序").font(.system(size: 11.5)).foregroundStyle(SafariColors.secondaryText).padding(.bottom, 2)
                ForEach(settingsStore.startPageConfig.sectionOrder) { section in
                    sectionRow(section: section)
                        .onDrag { draggedSection = section; return NSItemProvider(object: section.rawValue as NSString) }
                        .onDrop(of: [UTType.text], delegate: StartPageSectionDropDelegate(target: section, draggedSection: $draggedSection, settingsStore: settingsStore))
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: showBackgroundImageBinding) {
                    HStack(spacing: 6) {
                        Image(systemName: SafariSymbols.backgroundImage).font(.system(size: 12.5)).foregroundStyle(iconForeground).frame(width: 16)
                        Text("背景图像").font(.system(size: 12.5)).foregroundStyle(SafariColors.primaryText)
                    }
                }.toggleStyle(.checkbox).frame(height: 22, alignment: .leading)
                if settingsStore.startPageConfig.showBackgroundImage {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Self.orderedWallpaperPresets) { preset in
                                StartPageWallpaperSwatch(preset: preset, customImagePath: settingsStore.startPageConfig.customBackgroundImagePath, isSelected: settingsStore.startPageConfig.backgroundPreset == preset) { selectPreset(preset) }
                            }
                        }.padding(.vertical, 2)
                    }.frame(width: 216, height: 84).clipped()
                }
            }
        }.padding(12).frame(width: 240).fixedSize(horizontal: true, vertical: true)
    }

    private func selectPreset(_ preset: StartPageBackgroundPreset) {
        if preset == .customImage && (settingsStore.startPageConfig.customBackgroundImagePath == nil || settingsStore.startPageConfig.backgroundPreset == .customImage) {
            StartPageBackgroundPicker.chooseCustomImage { path in settingsStore.startPageConfig.customBackgroundImagePath = path; settingsStore.startPageConfig.backgroundPreset = .customImage }
        } else {
            withAnimation(SafariAnimation.hover) { settingsStore.startPageConfig.backgroundPreset = preset }
        }
    }

    @ViewBuilder
    private func sectionRow(section: StartPageSectionKind) -> some View {
        let binding = Binding<Bool>(get: { settingsStore.startPageConfig.isEnabled(section) }, set: { settingsStore.startPageConfig.setEnabled($0, for: section) })
        Toggle(isOn: binding) {
            HStack(spacing: 6) {
                Image(systemName: Self.sectionSymbols[section] ?? "star").font(.system(size: 12.5)).frame(width: 16).foregroundStyle(iconForeground)
                Text(section.displayTitle).font(.system(size: 12.5)).foregroundStyle(SafariColors.primaryText).lineLimit(1)
            }
        }.toggleStyle(.checkbox).frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(draggedSection == section ? SafariColors.controlAccent.opacity(0.12) : .clear))
    }
}

@MainActor
private struct StartPageSectionDropDelegate: DropDelegate {
    let target: StartPageSectionKind
    @Binding var draggedSection: StartPageSectionKind?
    let settingsStore: SettingsStore
    func dropEntered(info: DropInfo) {
        guard let draggedSection, draggedSection != target,
              let from = settingsStore.startPageConfig.sectionOrder.firstIndex(of: draggedSection),
              let to = settingsStore.startPageConfig.sectionOrder.firstIndex(of: target) else { return }
        withAnimation(SafariAnimation.tabSwitch) { settingsStore.moveStartPageSection(from: from, to: to) }
    }
    func performDrop(info: DropInfo) -> Bool { draggedSection = nil; return true }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
}
