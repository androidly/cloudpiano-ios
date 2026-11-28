import SwiftUI

/// 设置页：MIDI 与音频、外观与 8 套主题波纹切换、曲库与版本（版本下方含「关于 — 听闻」）
struct SettingsView: View {
    @EnvironmentObject var theme: ThemeController
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var midi: MidiEngine
    @EnvironmentObject var config: AppConfig
    @Environment(\.dismiss) var dismiss

    @State private var extraCount = ScoreLib.shared.extraCount()
    @State private var resetDone = false

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.4.4"
    }

    var body: some View {
        let pal = theme.palette
        NavigationView {
            ZStack {
                LinearGradient(colors: [pal.bgTop, pal.bgBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        // 1. MIDI 与演奏配置
                        sectionBlock("MIDI 与演奏", pal: pal) {
                            VStack(spacing: 10) {
                                HStack {
                                    Text("开弹前倒计时")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(pal.textPrimary)
                                    Spacer()
                                    HStack(spacing: 6) {
                                        ForEach([(0, "关闭"), (1500, "1.5s"), (3000, "3.0s")], id: \.0) { ms, label in
                                            let on = config.countdownMs == ms
                                            Button {
                                                config.countdownMs = ms
                                            } label: {
                                                Text(label)
                                                    .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                                                    .foregroundColor(on ? pal.onAccent : pal.textSecondary)
                                                    .padding(.horizontal, 10)
                                                    .frame(height: 26)
                                                    .background(Capsule().fill(on ? pal.accent : pal.surfaceChip))
                                            }
                                            .buttonStyle(BouncyButtonStyle())
                                        }
                                    }
                                }

                                Divider().overlay(pal.borderTop.opacity(0.35))

                                HStack {
                                    Text("默认键位队列")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(pal.textPrimary)
                                    Spacer()
                                    HStack(spacing: 6) {
                                        ForEach([88, 36, 21, 15], id: \.self) { k in
                                            let on = config.activeKeys == k
                                            Button {
                                                player.syncDefaultQueueForKeys(k)
                                            } label: {
                                                Text("\(k)键")
                                                    .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                                                    .foregroundColor(on ? pal.onAccent : pal.textSecondary)
                                                    .padding(.horizontal, 9)
                                                    .frame(height: 26)
                                                    .background(Capsule().fill(on ? pal.accent : pal.surfaceChip))
                                            }
                                            .buttonStyle(BouncyButtonStyle())
                                        }
                                    }
                                }
                            }
                            .padding(14)
                        }

                        // 2. 外观与 8 套液态玻璃主题
                        sectionBlock("外观与主题", pal: pal) {
                            VStack(alignment: .leading, spacing: 10) {
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                    ForEach(0..<GlassThemes.count, id: \.self) { idx in
                                        let candidate = GlassThemes.build(index: idx)
                                        let on = theme.themeIndex == idx
                                        Button {
                                            theme.switchTheme(to: idx)
                                        } label: {
                                            HStack(spacing: 8) {
                                                Circle()
                                                    .fill(candidate.accent)
                                                    .frame(width: 14, height: 14)
                                                Text(candidate.name)
                                                    .font(.system(size: 12.5, weight: on ? .semibold : .regular))
                                                    .foregroundColor(on ? pal.accent : pal.textPrimary)
                                                Spacer()
                                                if on {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 11, weight: .bold))
                                                        .foregroundColor(pal.accent)
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .frame(height: 36)
                                            .background(
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .fill(on ? pal.accentSoft : pal.surfaceChip)
                                            )
                                        }
                                        .buttonStyle(BouncyButtonStyle())
                                    }
                                }
                            }
                            .padding(14)
                        }

                        // 3. 曲库与版本（在版本下方展示：关于 — 听闻）
                        sectionBlock("曲库与版本", pal: pal) {
                            VStack(spacing: 0) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("增量曲库缓存")
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundColor(pal.textPrimary)
                                        Text("共 \(player.allSongs.count) 首 · 增量 \(extraCount) 首")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(pal.textSecondary)
                                    }
                                    Spacer()
                                    Button("重置内置") {
                                        ScoreLib.shared.clearExtra()
                                        config.libVersion = ""
                                        extraCount = 0
                                        resetDone = true
                                        player.loadLibrary()
                                    }
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(pal.accent)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)

                                Divider().overlay(pal.borderTop.opacity(0.35)).padding(.horizontal, 14)

                                HStack {
                                    Text("版本")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(pal.textPrimary)
                                    Spacer()
                                    Text("v\(appVersion)")
                                        .font(.system(size: 12.5))
                                        .foregroundColor(pal.textSecondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)

                                Divider().overlay(pal.borderTop.opacity(0.35)).padding(.horizontal, 14)

                                HStack {
                                    Text("关于")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(pal.textPrimary)
                                    Spacer()
                                    Text("听闻")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(pal.textSecondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle("配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundColor(pal.accent)
                }
            }
            .alert("已重置", isPresented: $resetDone) {
                Button("好的", role: .cancel) {}
            } message: {
                Text("已清理增量曲库缓存并重新加载内置曲库。")
            }
        }
    }

    private func sectionBlock<Content: View>(_ title: String, pal: GlassPalette, @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(pal.accent)
                .padding(.leading, 6)
            GlassCard(palette: pal, cornerRadius: 18) {
                content()
            }
        }
    }
}
