import SwiftUI

struct LibraryTabView: View {
    @EnvironmentObject var theme: ThemeController
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var config: AppConfig

    let onJumpToStudio: () -> Void

    @State private var query = ""
    @State private var toastMsg: String? = nil

    private var filteredSongs: [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let keyFilter = config.libKeyFilter
        let cat = SongCategory(rawValue: config.libCategory) ?? .all
        let sort = SongSortMode(rawValue: config.sortMode) ?? .time
        let asc = config.sortAsc

        var list = player.allSongs.filter { s in
            if keyFilter > 0 && s.keys != keyFilter { return false }
            if cat != .all && !cat.matches(s) { return false }
            if !q.isEmpty && !s.name.lowercased().contains(q) { return false }
            return true
        }

        list.sort { a, b in
            let res: Bool
            switch sort {
            case .time: res = a.t < b.t
            case .name: res = a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .duration: res = a.durMs < b.durMs
            case .keys: res = a.keys < b.keys
            case .density: res = a.density < b.density
            }
            return asc ? res : !res
        }
        return list
    }

    var body: some View {
        let pal = theme.palette
        let items = filteredSongs

        VStack(spacing: 8) {
            // 搜索框
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(pal.textSecondary)
                TextField("搜索曲名（共 \(items.count) 首）", text: $query)
                    .font(.system(size: 13.5))
                    .foregroundColor(pal.textPrimary)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(pal.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pal.surfaceElevated))
            .padding(.horizontal, 14)

            // 键数与分类筛选 + 排序
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach([0, 88, 36, 21, 15], id: \.self) { k in
                        let on = config.libKeyFilter == k
                        Button {
                            config.libKeyFilter = k
                        } label: {
                            Text(k == 0 ? "全键位" : "\(k)键")
                                .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                                .foregroundColor(on ? pal.onAccent : pal.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(Capsule().fill(on ? pal.accent : pal.surfaceElevated))
                        }
                        .buttonStyle(BouncyButtonStyle())
                    }

                    Divider().frame(height: 16)

                    ForEach(SongCategory.allCases) { cat in
                        let on = config.libCategory == cat.rawValue
                        Button {
                            config.libCategory = cat.rawValue
                        } label: {
                            Text(cat.title)
                                .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                                .foregroundColor(on ? pal.accent : pal.textSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(Capsule().fill(on ? pal.accentSoft : pal.surfaceElevated))
                        }
                        .buttonStyle(BouncyButtonStyle())
                    }
                }
                .padding(.horizontal, 14)
            }

            // 排序条
            HStack(spacing: 6) {
                ForEach(SongSortMode.allCases) { sm in
                    let on = config.sortMode == sm.rawValue
                    Button {
                        if on {
                            config.sortAsc.toggle()
                        } else {
                            config.sortMode = sm.rawValue
                            config.sortAsc = false
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(sm.title)
                            if on {
                                Image(systemName: config.sortAsc ? "arrow.up" : "arrow.down")
                                    .font(.system(size: 9, weight: .bold))
                            }
                        }
                        .font(.system(size: 11, weight: on ? .semibold : .regular))
                        .foregroundColor(on ? pal.accent : pal.textSecondary)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? pal.accentSoft : Color.clear))
                    }
                    .buttonStyle(BouncyButtonStyle())
                }
                Spacer()
                Text("\(items.count) 首")
                    .font(.system(size: 11))
                    .foregroundColor(pal.textSecondary)
            }
            .padding(.horizontal, 14)

            // 曲目列表（带 1-based 编号与快速回顶/回底）
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    if items.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "music.note")
                                .font(.system(size: 28))
                                .foregroundColor(pal.textSecondary.opacity(0.6))
                            Text(player.allSongs.isEmpty ? "暂无曲库，可在概览页点击「检查更新」" : "没有匹配的曲目")
                                .font(.system(size: 13))
                                .foregroundColor(pal.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, song in
                                    let isCurrent = player.song?.id == song.id
                                    HStack(spacing: 8) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .foregroundColor(isCurrent ? pal.accent : pal.textSecondary)
                                            .frame(width: 34, alignment: .trailing)

                                        Button {
                                            player.select(song, autoPlay: false)
                                            onJumpToStudio()
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(song.name)
                                                    .font(.system(size: 13.5, weight: isCurrent ? .semibold : .regular))
                                                    .foregroundColor(isCurrent ? pal.accent : pal.textPrimary)
                                                    .lineLimit(1)
                                                Text("\(song.keysLabel) · \(song.durationText) · \(song.events) 批")
                                                    .font(.system(size: 10.5))
                                                    .foregroundColor(pal.textSecondary)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            let added = player.addToQueue(song)
                                            showToast(added ? "已加入播放列表" : "已在列表中")
                                        } label: {
                                            Image(systemName: "text.badge.plus")
                                                .font(.system(size: 14))
                                                .foregroundColor(pal.textSecondary)
                                                .frame(width: 30, height: 30)
                                        }
                                        .buttonStyle(BouncyButtonStyle())

                                        Button {
                                            player.select(song, autoPlay: true)
                                            onJumpToStudio()
                                        } label: {
                                            Image(systemName: "play.circle.fill")
                                                .font(.system(size: 20))
                                                .foregroundColor(pal.accent)
                                        }
                                        .buttonStyle(BouncyButtonStyle())
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 46)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(isCurrent ? pal.accentSoft : pal.surfaceElevated.opacity(0.65))
                                    )
                                    .id(song.id)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 56)
                        }
                    }

                    // 悬浮快捷定位按钮（定位当前 / 顶部 / 底部）
                    if !items.isEmpty {
                        VStack(spacing: 6) {
                            if let cur = player.song, items.contains(where: { $0.id == cur.id }) {
                                quickNavBtn("scope", pal: pal) {
                                    withAnimation { proxy.scrollTo(cur.id, anchor: .center) }
                                }
                            }
                            quickNavBtn("arrow.up.to.line", pal: pal) {
                                guard let first = items.first else { return }
                                withAnimation { proxy.scrollTo(first.id, anchor: .top) }
                            }
                            quickNavBtn("arrow.down.to.line", pal: pal) {
                                guard let last = items.last else { return }
                                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                            }
                        }
                        .padding(.trailing, 16)
                        .padding(.bottom, 10)
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            if let msg = toastMsg {
                Text(msg)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(pal.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(pal.accent))
                    .padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func quickNavBtn(_ systemName: String, pal: GlassPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(pal.accent)
                .frame(width: 32, height: 32)
                .background(
                    Circle()
                        .fill(pal.bgTop.opacity(0.9))
                        .overlay(Circle().stroke(pal.borderTop.opacity(0.6), lineWidth: 0.8))
                )
        }
        .buttonStyle(BouncyButtonStyle())
    }

    private func showToast(_ msg: String) {
        withAnimation { toastMsg = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            withAnimation { if toastMsg == msg { toastMsg = nil } }
        }
    }
}
