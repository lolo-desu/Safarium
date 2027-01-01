import AppKit
import SwiftUI

public struct HistoryListView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @State private var searchQuery = ""
    @State private var isClearConfirmPresented = false

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    @inline(__always) nonisolated private static func scanASCII(_ b: UnsafeBufferPointer<UInt8>, _ nb: UnsafeBufferPointer<UInt8>) -> Bool {
        let n = nb.count; if n == 0 { return true }; if b.count < n { return false }
        let lim = b.count - n, f = nb[0]
        for i in 0...lim {
            var c0 = b[i]; if c0 >= 65 && c0 <= 90 { c0 &+= 32 }; if c0 != f { continue }
            var j = 1; while j < n { var c = b[i + j]; if c >= 65 && c <= 90 { c &+= 32 }; if c != nb[j] { break }; j &+= 1 }
            if j == n { return true }
        }
        return false
    }

    @inline(__always) nonisolated private static func utf8ContainsASCII(_ s: String, _ nb: UnsafeBufferPointer<UInt8>) -> Bool {
        if let r = s.utf8.withContiguousStorageIfAvailable({ scanASCII($0, nb) }) { return r }
        var copy = s; return copy.withUTF8 { scanASCII($0, nb) }
    }

    nonisolated public static func groupHistoryByDay(_ entries: [HistoryEntry], query: String, now: Date = Date(), calendar: Calendar = .current) -> [(String, [HistoryEntry])] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let todayStart = calendar.startOfDay(for: now), todayRef = todayStart.timeIntervalSinceReferenceDate
        let yesterdayRef = (calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart.addingTimeInterval(-86400)).timeIntervalSinceReferenceDate
        let tomorrowRef = (calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86400)).timeIntervalSinceReferenceDate
        let qBytes = Array(q.utf8), isASCII = qBytes.allSatisfy { $0 < 0x80 }
        let needle = isASCII ? qBytes.map { ($0 >= 65 && $0 <= 90) ? ($0 &+ 32) : $0 } : [], qLower = isASCII ? "" : q.lowercased()
        var today: [HistoryEntry] = [], yesterday: [HistoryEntry] = [], earlier: [HistoryEntry] = []
        needle.withUnsafeBufferPointer { nb in
            for e in entries {
                if !qBytes.isEmpty {
                    let hit = isASCII ? (utf8ContainsASCII(e.title, nb) || utf8ContainsASCII(e.domain, nb) || utf8ContainsASCII(e.urlString, nb))
                        : (e.title.lowercased().contains(qLower) || e.domain.lowercased().contains(qLower) || e.urlString.lowercased().contains(qLower))
                    if !hit { continue }
                }
                let t = e.visitedAt.timeIntervalSinceReferenceDate
                if t >= todayRef && t < tomorrowRef { today.append(e) } else if t >= yesterdayRef && t < todayRef { yesterday.append(e) } else { earlier.append(e) }
            }
        }
        var out: [(String, [HistoryEntry])] = []
        if !today.isEmpty { out.append(("今天", today)) }; if !yesterday.isEmpty { out.append(("昨天", yesterday)) }; if !earlier.isEmpty { out.append(("更早", earlier)) }
        return out
    }

    public var body: some View {
        let sections = Self.groupHistoryByDay(appState.history, query: searchQuery)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                CapsuleSearchField("搜索历史记录", text: $searchQuery)
                Button { isClearConfirmPresented = true } label: {
                    Text("清除").font(.system(size: 12)).foregroundStyle(Color.primary.opacity(appState.history.isEmpty ? 0.35 : 0.82))
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Capsule().fill(SafariColors.dyn(0x000000, 0xFFFFFF, lightAlpha: 0.065, darkAlpha: 0.11)))
                        .contentShape(Capsule())
                }.buttonStyle(.plain).disabled(appState.history.isEmpty)
            }.padding(.horizontal, 13).padding(.top, 5).padding(.bottom, 8)
            ScrollView(.vertical, showsIndicators: true) {
                if sections.isEmpty {
                    SidebarListEmptyState(systemImage: SafariSymbols.history, title: searchQuery.isEmpty ? "暂无浏览历史" : "未找到匹配的历史记录")
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(sections, id: \.0) { title, entries in
                            Text(title).font(SafariTypography.sidebarSectionHeader).foregroundStyle(SafariColors.secondaryText)
                                .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                            ForEach(entries) { HistoryEntryRow(entry: $0, appState: appState, windowState: windowState) }
                        }
                    }.padding(.horizontal, 8).padding(.bottom, 12)
                }
            }.clipped()
        }
        .confirmationDialog("清除历史记录", isPresented: $isClearConfirmPresented, titleVisibility: .visible) {
            Button("清除全部历史记录", role: .destructive) { appState.clearHistory() }
            Button("同时清除缓存与 Cookie", role: .destructive) { appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: true) }
            Button("取消", role: .cancel) {}
        } message: { Text("清除历史记录将移除你访问过的网站列表，此操作不可撤销。") }
    }
}

private struct HistoryEntryRow: View {
    let entry: HistoryEntry, appState: AppState, windowState: BrowserWindowState
    @State private var isHovered = false
    private static let timeFormatter: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    private func open() { appState.navigateActiveTab(to: entry.urlString, in: windowState) }
    private func delete() { withAnimation(SafariAnimation.tabSwitch) { appState.deleteHistoryEntry(id: entry.id) } }

    var body: some View {
        HoverActionRow {
            HStack(spacing: 7) {
                Button(action: open) {
                    HStack(spacing: 7) {
                        SiteIconBadge(title: entry.title, domain: entry.domain, favicon: appState.favicon(for: entry.urlString), size: 18, cornerRadius: 4)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title).font(.system(size: 12)).foregroundStyle(SafariColors.primaryText).lineLimit(1)
                            Text("\(entry.domain) · \(Self.timeFormatter.string(from: entry.visitedAt))").font(.system(size: 10)).foregroundStyle(SafariColors.tertiaryText).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if isHovered {
                    Button(action: delete) {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(SafariColors.secondaryText).frame(width: 16, height: 16)
                    }.buttonStyle(.plain).help("删除记录")
                }
            }.padding(.vertical, 5)
        }
        .onHover { if isHovered != $0 { isHovered = $0 } }
        .contextMenu {
            Button("打开", action: open); Button("在新标签页中打开") { _ = appState.createTab(in: windowState, urlString: entry.urlString, select: true) }
            Button("拷贝链接") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(entry.urlString, forType: .string) }
            Divider(); Button("从历史记录中删除", role: .destructive, action: delete)
        }
    }
}
