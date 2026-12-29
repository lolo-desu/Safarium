import SwiftUI
import UniformTypeIdentifiers

public struct StartPageCustomizePopover: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @ObservedObject var settingsStore: SettingsStore
    @State private var draggedSection: StartPageSectionKind?

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    private var iconForeground: Color {
        controlActiveState == .inactive ? Color.primary.opacity(0.58) : Color.primary
    }

    private var orderedWallpaperPresets: [StartPageBackgroundPreset] {
        // Native macOS 26 Safari (`active/03-startpage-customize-popover.png`) places custom photo `+` first
        // and omits `.minimalSystem` (unchecking "背景图像" disables the wallpaper cleanly).
        var ordered: [StartPageBackgroundPreset] = [.customImage]
        for preset in StartPageBackgroundPreset.allCases where preset != .customImage && preset != .minimalSystem {
            ordered.append(preset)
        }
        return ordered
    }

    private var showBackgroundImageBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.startPageConfig.showBackgroundImage },
            set: { enabled in
                withAnimation(SafariAnimation.hover) {
                    settingsStore.startPageConfig.showBackgroundImage = enabled
                    // Auto-activate default Tahoe wallpaper so toggling "背景图像" ON immediately shows a wallpaper
                    if enabled && settingsStore.startPageConfig.backgroundPreset == .minimalSystem {
                        settingsStore.startPageConfig.backgroundPreset = .tahoeGlass
                    }
                }
            }
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top sync toggle matching native macOS 26 Safari popover
            Toggle(isOn: $settingsStore.startPageConfig.useSameConfigAcrossWindows) {
                Text("在所有设备上使用起始页")
                    .font(.system(size: 12.5))
                    .foregroundStyle(SafariColors.primaryText)
            }
            .toggleStyle(.checkbox)
            .frame(height: 22, alignment: .leading)

            Divider()

            // Reorderable sections list (compact 24–26pt native row pitch, flush checkbox alignment)
            VStack(alignment: .leading, spacing: 2) {
                Text("拖移以重新排序")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(SafariColors.secondaryText)
                    .padding(.bottom, 2)

                ForEach(settingsStore.startPageConfig.sectionOrder) { section in
                    sectionRow(section: section)
                        .onDrag {
                            draggedSection = section
                            return NSItemProvider(object: section.rawValue as NSString)
                        }
                        .onDrop(
                            of: [UTType.text],
                            delegate: StartPageSectionDropDelegate(
                                target: section,
                                draggedSection: $draggedSection,
                                settingsStore: settingsStore
                            )
                        )
                }
            }

            Divider()

            // Background image toggle + native 100×80pt horizontal tile carousel (`active/03-startpage-customize-popover.png`)
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: showBackgroundImageBinding) {
                    HStack(spacing: 6) {
                        Image(systemName: SafariSymbols.backgroundImage)
                            .font(.system(size: 12.5))
                            .foregroundStyle(iconForeground)
                            .frame(width: 16, alignment: .center)
                        Text("背景图像")
                            .font(.system(size: 12.5))
                            .foregroundStyle(SafariColors.primaryText)
                    }
                }
                .toggleStyle(.checkbox)
                .frame(height: 22, alignment: .leading)

                if settingsStore.startPageConfig.showBackgroundImage {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(orderedWallpaperPresets) { preset in
                                StartPageWallpaperSwatch(
                                    preset: preset,
                                    customImagePath: settingsStore.startPageConfig.customBackgroundImagePath,
                                    isSelected: settingsStore.startPageConfig.backgroundPreset == preset
                                ) {
                                    if preset == .customImage {
                                        if settingsStore.startPageConfig.customBackgroundImagePath == nil
                                            || settingsStore.startPageConfig.backgroundPreset == .customImage
                                        {
                                            StartPageBackgroundPicker.chooseCustomImage { path in
                                                settingsStore.startPageConfig.customBackgroundImagePath = path
                                                settingsStore.startPageConfig.backgroundPreset = .customImage
                                            }
                                        } else {
                                            withAnimation(SafariAnimation.hover) {
                                                settingsStore.startPageConfig.backgroundPreset = .customImage
                                            }
                                        }
                                    } else {
                                        withAnimation(SafariAnimation.hover) {
                                            settingsStore.startPageConfig.backgroundPreset = preset
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    // Strictly bound horizontal ScrollView to inner popover width (240 - 24 = 216pt,
                    // matching native Safari `active/03` 240pt popover with 100+10+100pt tiles).
                    .frame(width: 216, height: 84)
                    .clipped()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: 240)
        .fixedSize(horizontal: true, vertical: true)
    }

    @ViewBuilder
    private func sectionRow(section: StartPageSectionKind) -> some View {
        let isEnabledBinding = Binding<Bool>(
            get: { settingsStore.startPageConfig.isEnabled(section) },
            set: { settingsStore.startPageConfig.setEnabled($0, for: section) }
        )

        Toggle(isOn: isEnabledBinding) {
            HStack(spacing: 6) {
                Image(systemName: symbolForSection(section))
                    .font(.system(size: 12.5))
                    .frame(width: 16, alignment: .center)
                    .foregroundStyle(iconForeground)
                Text(section.displayTitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(SafariColors.primaryText)
                    .lineLimit(1)
            }
        }
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(draggedSection == section ? SafariColors.controlAccent.opacity(0.12) : Color.clear)
        )
    }

    private func symbolForSection(_ section: StartPageSectionKind) -> String {
        switch section {
        case .favorites: return "star"
        case .frequentlyVisited: return "clock"
        case .privacyReport: return "shield.lefthalf.filled"
        case .readingList: return "eyeglasses"
        case .recentlyClosed: return "square.on.square"
        }
    }
}

@MainActor
private struct StartPageSectionDropDelegate: DropDelegate {
    let target: StartPageSectionKind
    @Binding var draggedSection: StartPageSectionKind?
    let settingsStore: SettingsStore

    func dropEntered(info: DropInfo) {
        guard let draggedSection,
              draggedSection != target,
              let fromIndex = settingsStore.startPageConfig.sectionOrder.firstIndex(of: draggedSection),
              let toIndex = settingsStore.startPageConfig.sectionOrder.firstIndex(of: target)
        else { return }

        withAnimation(SafariAnimation.tabSwitch) {
            settingsStore.moveStartPageSection(from: fromIndex, to: toIndex)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedSection = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
