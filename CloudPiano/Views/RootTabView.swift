import SwiftUI

struct RootTabView: View {
    @EnvironmentObject var theme: ThemeController
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var midi: MidiEngine
    @EnvironmentObject var config: AppConfig
    @StateObject private var pip = PiPController.shared

    @State private var tab = 0
    @State private var showSettings = false

    var body: some View {
        let pal = theme.palette
        ZStack {
            LinearGradient(
                colors: [pal.bgTop, pal.bgBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            // 画中画离屏承载层（极小透明但不隐藏，确保系统允许任意时刻拉起画中画）
            PiPHostView()
                .frame(width: 2, height: 2)
                .opacity(0.01)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar(pal: pal)

                // 内容区（带柔和切换动画）
                ZStack {
                    if tab == 0 {
                        OverviewTabView(onJumpToStudio: { withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { tab = 2 } },
                                        onJumpToLibrary: { withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { tab = 1 } })
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    } else if tab == 1 {
                        LibraryTabView(onJumpToStudio: { withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { tab = 2 } })
                            .transition(.opacity)
                    } else {
                        StudioTabView()
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.22), value: tab)

                if tab != 2, let cur = player.song {
                    miniPlayerBar(song: cur, pal: pal)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                }

                bottomTabBar(pal: pal)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(theme)
                .environmentObject(player)
                .environmentObject(midi)
                .environmentObject(config)
        }
    }

    private func topBar(pal: GlassPalette) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("云弹琴")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(pal.textPrimary)
                Text(midi.virtualSourceReady ? "CoreMIDI 已就绪 · \(midi.destinations.count) 端口" : "CoreMIDI 初始化中")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(midi.virtualSourceReady ? pal.accent : pal.textSecondary)
            }

            Spacer()

            // 一键弹出/收起画中画迷你悬浮窗
            if pip.isSupported {
                Button {
                    pip.toggle()
                } label: {
                    Image(systemName: pip.isActive ? "pip.exit" : "pip.enter")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(pip.isActive ? pal.onAccent : pal.accent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(pip.isActive ? pal.accent : pal.surfaceElevated))
                }
                .buttonStyle(BouncyButtonStyle())
            }

            // 一键水波纹切主题
            Button {
                theme.cycleNext(origin: CGPoint(x: UIScreen.main.bounds.width - 72, y: 64))
            } label: {
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(pal.accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(pal.surfaceElevated))
            }
            .buttonStyle(BouncyButtonStyle())

            // 设置入口
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(pal.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(pal.surfaceElevated))
            }
            .buttonStyle(BouncyButtonStyle())
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func miniPlayerBar(song: Song, pal: GlassPalette) -> some View {
        GlassCard(palette: pal, cornerRadius: 16) {
            HStack(spacing: 10) {
                Button {
                    withAnimation { tab = 2 }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(pal.textPrimary)
                            .lineLimit(1)
                        Text("\(PlayerEngine.formatMs(player.currentMs)) / \(PlayerEngine.formatMs(player.totalMs)) · \(song.keysLabel)")
                            .font(.system(size: 10.5))
                            .foregroundColor(pal.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                Button {
                    player.prev()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 13))
                        .foregroundColor(pal.textPrimary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(BouncyButtonStyle())

                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(pal.onAccent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(pal.accent))
                }
                .buttonStyle(BouncyButtonStyle())

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 13))
                        .foregroundColor(pal.textPrimary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(BouncyButtonStyle())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func bottomTabBar(pal: GlassPalette) -> some View {
        let items: [(Int, String, String)] = [
            (0, "概览", "square.grid.2x2.fill"),
            (1, "曲库", "music.note.list"),
            (2, "演奏台", "pianokeys.inverse")
        ]
        return HStack(spacing: 8) {
            ForEach(items, id: \.0) { idx, label, icon in
                let active = (tab == idx)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { tab = idx }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .font(.system(size: 14, weight: .semibold))
                        Text(label)
                            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                    }
                    .foregroundColor(active ? pal.onAccent : pal.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(active ? pal.accent : Color.clear)
                    )
                }
                .buttonStyle(BouncyButtonStyle())
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(pal.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(pal.borderTop.opacity(0.6), lineWidth: 0.8)
                )
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}
