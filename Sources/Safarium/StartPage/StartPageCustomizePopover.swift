import SwiftUI
import UniformTypeIdentifiers

public struct StartPageCustomizePopover: View {
    @ObservedObject var settingsStore: SettingsStore
    @State private var draggedSection: StartPageSectionKind?

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top sync toggle matching native macOS 26 Safari popover (`06-sidebar-tabgroups.png`)
            Toggle(isOn: $settingsStore.startPageConfig.useSameConfigAcrossWindows) {
                Text("在所有设备上使用起始页")
                    .font(.system(size: 12.5))
                    .foregroundStyle(SafariColors.primaryText)
            }
            .toggleStyle(.checkbox)
            .frame(height: 22, alignment: .leading)

            Divider()

            // Reorderable sections list (compact 26pt native row pitch, flush checkbox alignment)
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

            // Background image toggle + native thumbnail grid (custom photo `+` tile + built-in wallpapers)
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $settingsStore.startPageConfig.showBackgroundImage) {
                    HStack(spacing: 6) {
                        Image(systemName: SafariSymbols.backgroundImage)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.primary.opacity(0.80))
                            .frame(width: 16, alignment: .center)
                        Text("背景图像")
                            .font(.system(size: 12.5))
                            .foregroundStyle(SafariColors.primaryText)
                    }
                }
                .toggleStyle(.checkbox)
                .frame(height: 22, alignment: .leading)

                if settingsStore.startPageConfig.showBackgroundImage {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(52), spacing: 8), count: 4),
                        spacing: 8
                    ) {
                        ForEach(StartPageBackgroundPreset.allCases) { preset in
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
                    .padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: 256)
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
                    .foregroundStyle(Color.primary.opacity(0.80))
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
                .fill(draggedSection == section ? Color.accentColor.opacity(0.12) : Color.clear)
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
