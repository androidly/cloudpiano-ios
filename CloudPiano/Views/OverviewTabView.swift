import SwiftUI

struct OverviewTabView: View {
    @EnvironmentObject var theme: ThemeController
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var midi: MidiEngine
    @EnvironmentObject var config: AppConfig
    @StateObject private var updater = LibraryUpdater.shared
    @StateObject private var pip = PiPController.shared

    let onJumpToStudio: () -> Void
    let onJumpToLibrary: () -> Void

    @State private var infoTitle = ""
    @State private var infoBody = ""
    @State private var showInfo = false

    var body: some View {
        let pal = theme.palette
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                // 1. CoreMIDI 通道状态卡片
                GlassCard(palette: pal) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "cable.connector")
                                .foregroundColor(pal.accent)
                            Text("MIDI 通道输出")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(pal.textPrimary)
                            Button {
                                infoTitle = "MIDI 通道说明"
                                infoBody = "本应用已创建名为「CloudPiano MIDI」的虚拟 MIDI 输出源，并会自动发现已打开的钢琴 App 端口。打开你的钢琴软件后，在钢琴软件的 MIDI 输入里选择「CloudPiano MIDI」或直接点击开始演奏，即可通过 MIDI 通道实时发声。"
                                showInfo = true
                            } label: {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .foregroundColor(pal.textSecondary)
                            }
                            Spacer()
                            Button {
                                midi.refreshDestinations()
                            } label: {
                                Label("刷新", systemImage: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(pal.accent)
                            }
                            .buttonStyle(BouncyButtonStyle())
                        }

                        Text("当前目标：\(midi.currentTargetSummary)")
                            .font(.system(size: 12))
                            .foregroundColor(pal.textSecondary)

                        HStack(spacing: 8) {
                            Button {
                                midi.testNote(pitch88: 39) // C4 中央 C
                            } label: {
                                Label("测试发送 C4", systemImage: "waveform.path")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(pal.accent)
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(pal.accentSoft))
                            }
                            .buttonStyle(BouncyButtonStyle())

                            Button {
                                onJumpToStudio()
                            } label: {
                                Label("选择端口 / 演奏台", systemImage: "slider.horizontal.3")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(pal.onAccent)
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(pal.accent))
                            }
                            .buttonStyle(BouncyButtonStyle())
                        }
                    }
                    .padding(14)
                }

                // 2. 画中画迷你悬浮播控窗卡片
                GlassCard(palette: pal) {
                    VStack(spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text("画中画迷你悬浮窗")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(pal.textPrimary)
                                    Button {
                                        infoTitle = "画中画悬浮窗说明"
                                        infoBody = "切到钢琴 App 后，屏幕上会浮着可拖动、可缩放的迷你播控窗，实时显示曲名、进度与速度。点击小窗里的播放/暂停键即可控制演奏，快退/快进键对应上一首/下一首，点放大图标可秒回云弹琴换歌。"
                                        showInfo = true
                                    } label: {
                                        Image(systemName: "info.circle")
                                            .font(.system(size: 13))
                                            .foregroundColor(pal.textSecondary)
                                    }
                                }
                                Text(pip.isActive ? "悬浮小窗已开启 · 切回钢琴 App 可继续拖动控制" : "切后台自动弹出悬浮小窗，支持暂停与切歌")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(pip.isActive ? pal.accent : pal.textSecondary)
                            }
                            Spacer()
                            Button {
                                pip.toggle()
                            } label: {
                                Text(pip.isActive ? "关闭小窗" : "开启小窗")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(pip.isActive ? pal.danger : pal.onAccent)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(pip.isActive ? pal.danger.opacity(0.18) : pal.accent)
                                    )
                            }
                            .disabled(!pip.isSupported)
                            .buttonStyle(BouncyButtonStyle())
                        }

                        Divider().overlay(pal.borderTop.opacity(0.35))

                        HStack {
                            Text("切出应用时自动弹小窗")
                                .font(.system(size: 12.5))
                                .foregroundColor(pal.textSecondary)
                            Spacer()
                            Toggle("", isOn: $pip.autoStartWhenBackground)
                                .labelsHidden()
                                .tint(pal.accent)
                        }
                    }
                    .padding(14)
                }

                // 3. 后台保活与混音卡片
                GlassCard(palette: pal) {
                    VStack(spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text("后台持续发送 MIDI")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(pal.textPrimary)
                                    Button {
                                        infoTitle = "后台保活说明"
                                        infoBody = "切到目标钢琴 App 后，系统通常会挂起后台应用。开启此项会使用静音混音会话保持云弹琴在后台持续精准推送 MIDI 信号，且不会抢占钢琴 App 的声音。"
                                        showInfo = true
                                    } label: {
                                        Image(systemName: "info.circle")
                                            .font(.system(size: 13))
                                            .foregroundColor(pal.textSecondary)
                                    }
                                }
                                Text(midi.backgroundAlive ? "后台音频保活运行中 · 不抢占声音" : "开始演奏时自动启用后台保活")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(midi.backgroundAlive ? pal.accent : pal.textSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: $config.keepAliveInBackground)
                                .labelsHidden()
                                .tint(pal.accent)
                        }

                        Divider().overlay(pal.borderTop.opacity(0.35))

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("本机试听音源")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(pal.textPrimary)
                                Text("联机演奏时建议关闭，避免与钢琴 App 重音")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(pal.textSecondary)
                            }
                            Spacer()
                            Toggle("", isOn: $config.localPreviewAudio)
                                .labelsHidden()
                                .tint(pal.accent)
                                .onChange(of: config.localPreviewAudio) { on in
                                    if on { midi.ensureBackgroundAudioActive() }
                                }
                        }
                    }
                    .padding(14)
                }

                // 4. 曲库概览与在线更新
                GlassCard(palette: pal) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("曲库 · \(player.allSongs.count) 首")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(pal.textPrimary)
                                Text(updater.message.isEmpty ? (player.allSongs.isEmpty ? "请点击更新拉取云端曲库，或放入 index.bin" : "支持 88 / 36 / 21 / 15 键全自动映射") : updater.message)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(pal.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                Task {
                                    if let updated = await updater.runUpdate(currentSongs: player.allSongs, force: false) {
                                        player.replaceLibrary(updated)
                                    }
                                }
                            } label: {
                                Text(updater.running ? "\(Int(updater.progress * 100))%" : "检查更新")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(pal.accent)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(pal.accentSoft))
                            }
                            .disabled(updater.running)
                            .buttonStyle(BouncyButtonStyle())
                        }

                        if updater.running {
                            ProgressView(value: updater.progress)
                                .tint(pal.accent)
                        }

                        // 快捷 3 首曲目
                        let preview = Array(player.queue.prefix(3))
                        if !preview.isEmpty {
                            Divider().overlay(pal.borderTop.opacity(0.35))
                            ForEach(Array(preview.enumerated()), id: \.element.id) { idx, item in
                                Button {
                                    player.select(item, autoPlay: false)
                                    onJumpToStudio()
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(pal.accent)
                                            .frame(width: 20)
                                        Text(item.name)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundColor(pal.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(item.durationText)
                                            .font(.system(size: 11))
                                            .foregroundColor(pal.textSecondary)
                                    }
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                onJumpToLibrary()
                            } label: {
                                Text("查看全部曲库 →")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(pal.accent)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .alert(infoTitle, isPresented: $showInfo) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(infoBody)
        }
    }
}
