import SwiftUI
import UniformTypeIdentifiers

public struct StartPageCustomizePopover: View {
    @ObservedObject var settingsStore: SettingsStore
    @State private var draggedSection: StartPageSectionKind?
    @State private var hoveredSection: StartPageSectionKind?

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top sync toggle matching native macOS 26 Safari popover
            Toggle(isOn: $settingsStore.startPageConfig.useSameConfigAcrossWindows) {
                Text("在所有设备上使用起始页")
                    .font(.system(size: 12.5))
                    .foregroundStyle(SafariColors.primaryText)
            }
            .toggleStyle(.checkbox)

            Divider()

            // Reorderable sections list
            VStack(alignment: .leading, spacing: 3) {
                Text("拖移以重新排序")
                    .font(SafariTypography.sidebarSectionHeader)
                    .foregroundStyle(SafariColors.secondaryText)
                    .padding(.bottom, 2)

                ForEach(Array(settingsStore.startPageConfig.sectionOrder.enumerated()), id: \.element.id) { index, section in
                    sectionRow(section: section, index: index)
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

            // Background image toggle + expandable wallpaper swatches & photo picker
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle(isOn: $settingsStore.startPageConfig.showBackgroundImage) {
                        HStack(spacing: 6) {
                            Image(systemName: SafariSymbols.backgroundImage)
                                .font(.system(size: 12))
                                .foregroundStyle(SafariColors.secondaryText)
                                .frame(width: 16, alignment: .center)
                            Text("背景图像")
                                .font(.system(size: 12.5))
                        }
                    }
                    .toggleStyle(.checkbox)

                    Spacer()

                    if settingsStore.startPageConfig.showBackgroundImage {
                        Button("选取照片…") {
                            StartPageBackgroundPicker.chooseCustomImage { path in
                                settingsStore.startPageConfig.customBackgroundImagePath = path
                                settingsStore.startPageConfig.backgroundPreset = .customImage
                                settingsStore.startPageConfig.showBackgroundImage = true
                            }
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                    }
                }

                if settingsStore.startPageConfig.showBackgroundImage {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(50), spacing: 8), count: 4),
                        spacing: 8
                    ) {
                        ForEach(StartPageBackgroundPreset.allCases) { preset in
                            StartPageWallpaperSwatch(
                                preset: preset,
                                customImagePath: settingsStore.startPageConfig.customBackgroundImagePath,
                                isSelected: settingsStore.startPageConfig.backgroundPreset == preset
                            ) {
                                if preset == .customImage && settingsStore.startPageConfig.customBackgroundImagePath == nil {
                                    StartPageBackgroundPicker.chooseCustomImage { path in
                                        settingsStore.startPageConfig.customBackgroundImagePath = path
                                        settingsStore.startPageConfig.backgroundPreset = .customImage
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

                    Text(settingsStore.startPageConfig.backgroundPreset.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.secondaryText)
                }
            }
        }
        .padding(14)
        .frame(width: 256)
    }

    @ViewBuilder
    private func sectionRow(section: StartPageSectionKind, index: Int) -> some View {
        let total = settingsStore.startPageConfig.sectionOrder.count
        let isEnabledBinding = Binding<Bool>(
            get: { settingsStore.startPageConfig.isEnabled(section) },
            set: { settingsStore.startPageConfig.setEnabled($0, for: section) }
        )

        HStack(spacing: 6) {
            Toggle(isOn: isEnabledBinding) {
                HStack(spacing: 6) {
                    Image(systemName: symbolForSection(section))
                        .font(.system(size: 12))
                        .frame(width: 16, alignment: .center)
                        .foregroundStyle(SafariColors.secondaryText)
                    Text(section.displayTitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(SafariColors.primaryText)
                        .lineLimit(1)
                }
            }
            .toggleStyle(.checkbox)

            Spacer(minLength: 4)

            if hoveredSection == section {
                HStack(spacing: 1) {
                    Button {
                        withAnimation(SafariAnimation.tabSwitch) {
                            settingsStore.moveStartPageSection(from: index, to: index - 1)
                        }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.25 : 0.7)

                    Button {
                        withAnimation(SafariAnimation.tabSwitch) {
                            settingsStore.moveStartPageSection(from: index, to: index + 1)
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .disabled(index >= total - 1)
                    .opacity(index >= total - 1 ? 0.25 : 0.7)
                }
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(draggedSection == section ? Color.accentColor.opacity(0.12) : Color.clear)
        )
        .onHover { hovering in
            hoveredSection = hovering ? section : (hoveredSection == section ? nil : hoveredSection)
        }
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
