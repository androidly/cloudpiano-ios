import SwiftUI

struct StudioTabView: View {
    @EnvironmentObject var theme: ThemeController
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var midi: MidiEngine
    @EnvironmentObject var config: AppConfig

    @State private var draggingProgress: Double? = nil
    @State private var showQueueSheet = false

    var body: some View {
        let pal = theme.palette
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                // 1. 主播放卡片
                GlassCard(palette: pal) {
                    VStack(spacing: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(player.song?.name ?? "未选择曲目")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(pal.textPrimary)
                                    .lineLimit(1)
                                Text(statusSubtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(player.error != nil ? pal.danger : pal.textSecondary)
                            }
                            Spacer()
                            Button {
                                config.speed = 1.0
                                player.onParamsChanged()
                            } label: {
                                Text(String(format: "%.2fx", config.speed))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(pal.accent)
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .background(Capsule().fill(pal.accentSoft))
                            }
                            .buttonStyle(BouncyButtonStyle())
                        }

                        // 进度条（拖拽实时预览，松手精确 Seek）
                        let shownFrac = draggingProgress ?? player.progress
                        VStack(spacing: 4) {
                            Slider(
                                value: Binding(
                                    get: { shownFrac },
                                    set: { draggingProgress = $0 }
                                ),
                                in: 0...1,
                                onEditingChanged: { editing in
                                    if !editing, let target = draggingProgress {
                                        draggingProgress = nil
                                        player.seek(to: target)
                                    }
                                }
                            )
                            .tint(pal.accent)

                            HStack {
                                Text(PlayerEngine.formatMs(Int64(shownFrac * Double(player.totalMs))))
                                Spacer()
                                Text(PlayerEngine.formatMs(player.totalMs))
                            }
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(pal.textSecondary)
                        }

                        // 播放主控按钮行
                        HStack(spacing: 16) {
                            Button {
                                player.cyclePlayMode()
                            } label: {
                                Image(systemName: PlayerEngine.playModeSymbol(config.playMode))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(pal.textSecondary)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(BouncyButtonStyle())

                            Button { player.prev() } label: {
                                Image(systemName: "backward.end.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(pal.textPrimary)
                                    .frame(width: 40, height: 40)
                            }
                            .buttonStyle(BouncyButtonStyle())

                            Button { player.toggle() } label: {
                                ZStack {
                                    Circle()
                                        .fill(pal.accent)
                                        .frame(width: 54, height: 54)
                                    if player.state == .countdown {
                                        Text("\(player.countdownSec)")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundColor(pal.onAccent)
                                    } else {
                                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                                            .font(.system(size: 22, weight: .bold))
                                            .foregroundColor(pal.onAccent)
                                    }
                                }
                            }
                            .buttonStyle(BouncyButtonStyle())

                            Button { player.next() } label: {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(pal.textPrimary)
                                    .frame(width: 40, height: 40)
                            }
                            .buttonStyle(BouncyButtonStyle())

                            Button { showQueueSheet = true } label: {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(pal.textSecondary)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(BouncyButtonStyle())
                        }
                    }
                    .padding(14)
                }

                // 2. 实时可视化钢琴键盘（显示当前 MIDI 通道输出的音符，也可点击试音）
                GlassCard(palette: pal) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("实时 MIDI 键盘监看")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(pal.textPrimary)
                            Spacer()
                            Text("点击琴键可测试 MIDI 发声")
                                .font(.system(size: 10.5))
                                .foregroundColor(pal.textSecondary)
                        }
                        PianoKeyboardView(
                            activePitches: midi.activePitches,
                            accent: pal.accent,
                            onTapPitch: { pitch in midi.testNote(pitch88: pitch) }
                        )
                        .frame(height: 68)
                    }
                    .padding(12)
                }

                // 3. MIDI 端口选择卡片
                GlassCard(palette: pal) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("MIDI 输出目标")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(pal.textPrimary)
                            Spacer()
                            Button("刷新端口") { midi.refreshDestinations() }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(pal.accent)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                midiTargetPill(id: 0, title: "广播（虚拟源+全部）", pal: pal)
                                ForEach(midi.destinations) { dest in
                                    midiTargetPill(id: dest.id, title: dest.name, pal: pal)
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            compactSlider(
                                title: "MIDI 通道",
                                valueText: "CH \(config.midiChannel + 1)",
                                value: Binding(get: { Double(config.midiChannel) }, set: { config.midiChannel = Int($0) }),
                                range: 0...15,
                                pal: pal
                            )
                            compactSlider(
                                title: "按键力度",
                                valueText: "\(config.midiVelocity)",
                                value: Binding(get: { Double(config.midiVelocity) }, set: { config.midiVelocity = Int($0) }),
                                range: 30...127,
                                pal: pal
                            )
                        }
                    }
                    .padding(14)
                }

                // 4. 演奏参数微调（速度、按键时长、和弦错峰、模式、多指/升八度/拟人）
                GlassCard(palette: pal) {
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            compactSlider(
                                title: "速度",
                                valueText: String(format: "%.2fx", config.speed),
                                value: Binding(get: { Double(config.speed) }, set: { config.speed = Float($0) }),
                                range: 0.25...3.0,
                                onFinished: { player.onParamsChanged() },
                                pal: pal
                            )
                            compactSlider(
                                title: "延迟补偿",
                                valueText: "\(config.latencyMs)ms",
                                value: Binding(get: { Double(config.latencyMs) }, set: { config.latencyMs = Int($0) }),
                                range: -80...150,
                                pal: pal
                            )
                        }

                        HStack(spacing: 12) {
                            compactSlider(
                                title: "按键时长",
                                valueText: "\(config.pressMs)ms",
                                value: Binding(get: { Double(config.pressMs) }, set: { config.pressMs = Int($0) }),
                                range: 15...120,
                                pal: pal
                            )
                            compactSlider(
                                title: "和弦错峰",
                                valueText: config.strumMs == 0 ? "关" : "\(config.strumMs)ms",
                                value: Binding(get: { Double(config.strumMs) }, set: { config.strumMs = Int($0) }),
                                range: 0...18,
                                pal: pal
                            )
                        }

                        // 点按 / 齐按 / 长按
                        HStack(spacing: 6) {
                            ForEach([(0, "点按"), (1, "齐按"), (2, "长按")], id: \.0) { idx, name in
                                let on = config.pressMode == idx
                                Button {
                                    config.pressMode = idx
                                } label: {
                                    Text(name)
                                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                                        .foregroundColor(on ? pal.accent : pal.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 30)
                                        .background(RoundedRectangle(cornerRadius: 9).fill(on ? pal.accentSoft : pal.surfaceChip))
                                }
                                .buttonStyle(BouncyButtonStyle())
                            }
                        }

                        HStack(spacing: 6) {
                            toggleChip("多指和弦", isOn: config.multiFinger, pal: pal) {
                                config.multiFinger.toggle()
                                player.onParamsChanged()
                            }
                            toggleChip("升八度", isOn: config.transpose, pal: pal) {
                                config.transpose.toggle()
                                player.onParamsChanged()
                            }
                            toggleChip("拟人微抖", isOn: config.humanize, pal: pal) {
                                config.humanize.toggle()
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView()
                .environmentObject(theme)
                .environmentObject(player)
        }
    }

    private var statusSubtitle: String {
        if let err = player.error { return err }
        if player.state == .countdown { return "准备开始 · \(player.countdownSec)s" }
        if player.playing { return "正在通过 MIDI 通道演奏 · \(PlayerEngine.playModeLabel(config.playMode))" }
        return "就绪 · \(PlayerEngine.playModeLabel(config.playMode))"
    }

    private func midiTargetPill(id: Int32, title: String, pal: GlassPalette) -> some View {
        let on = config.selectedMidiTargetId == id
        return Button {
            config.selectedMidiTargetId = id
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                .foregroundColor(on ? pal.onAccent : pal.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Capsule().fill(on ? pal.accent : pal.surfaceChip))
        }
        .buttonStyle(BouncyButtonStyle())
    }

    private func compactSlider(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        onFinished: (() -> Void)? = nil,
        pal: GlassPalette
    ) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.system(size: 11)).foregroundColor(pal.textSecondary)
                Spacer()
                Text(valueText).font(.system(size: 11, weight: .semibold)).foregroundColor(pal.accent)
            }
            Slider(value: value, in: range, onEditingChanged: { editing in
                if !editing { onFinished?() }
            })
            .tint(pal.accent)
        }
        .frame(maxWidth: .infinity)
    }

    private func toggleChip(_ title: String, isOn: Bool, pal: GlassPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isOn ? pal.accent : pal.textSecondary.opacity(0.35))
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.system(size: 11.5, weight: isOn ? .semibold : .regular))
                    .foregroundColor(isOn ? pal.accent : pal.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9).fill(isOn ? pal.accentSoft : pal.surfaceChip))
        }
        .buttonStyle(BouncyButtonStyle())
    }
}

/// 精简 4 个八度（C3..B6）交互式可视化钢琴键盘，实时点亮当前 MIDI 音符
private struct PianoKeyboardView: View {
    let activePitches: Set<Int>
    let accent: Color
    let onTapPitch: (Int) -> Void

    // 88 键索引：C3 = 27, B6 = 74（覆盖绝大多数常用音区）
    private let whiteOffsets = [0, 2, 4, 5, 7, 9, 11]
    private let blackOffsets: [(Int, Double)] = [(1, 0.72), (3, 1.72), (6, 3.72), (8, 4.72), (10, 5.72)]

    var body: some View {
        GeometryReader { geo in
            let octaves = 4
            let totalWhites = octaves * 7
            let wKeyW = geo.size.width / CGFloat(totalWhites)
            let bKeyW = wKeyW * 0.62
            let bKeyH = geo.size.height * 0.60

            ZStack(alignment: .topLeading) {
                // 白键
                HStack(spacing: 1) {
                    ForEach(0..<totalWhites, id: \.self) { i in
                        let oct = i / 7
                        let pitch = 27 + oct * 12 + whiteOffsets[i % 7]
                        let lit = activePitches.contains(pitch)
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(lit ? accent : Color.white.opacity(0.92))
                            .onTapGesture { onTapPitch(pitch) }
                    }
                }

                // 黑键
                ForEach(0..<octaves, id: \.self) { oct in
                    ForEach(blackOffsets, id: \.0) { off, pos in
                        let pitch = 27 + oct * 12 + off
                        let lit = activePitches.contains(pitch)
                        let x = (CGFloat(oct * 7) + CGFloat(pos)) * wKeyW
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(lit ? accent : Color(hex: 0x161B22))
                            .frame(width: bKeyW, height: bKeyH)
                            .offset(x: x)
                            .onTapGesture { onTapPitch(pitch) }
                    }
                }
            }
        }
    }
}

/// 播放列表抽屉
private struct QueueSheetView: View {
    @EnvironmentObject var theme: ThemeController
    @EnvironmentObject var player: PlayerEngine
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let pal = theme.palette
        NavigationView {
            ZStack {
                LinearGradient(colors: [pal.bgTop, pal.bgBottom], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                List {
                    ForEach(Array(player.queue.enumerated()), id: \.element.id) { idx, song in
                        let isCur = player.song?.id == song.id
                        HStack {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(pal.textSecondary)
                                .frame(width: 30, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.name)
                                    .font(.system(size: 13.5, weight: isCur ? .semibold : .regular))
                                    .foregroundColor(isCur ? pal.accent : pal.textPrimary)
                                Text("\(song.keysLabel) · \(song.durationText)")
                                    .font(.system(size: 11))
                                    .foregroundColor(pal.textSecondary)
                            }
                            Spacer()
                            Button {
                                player.removeFromQueue(song)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundColor(pal.danger.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            player.playAt(idx, autoPlay: true)
                            dismiss()
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("播放列表（\(player.queue.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(pal.accent)
                }
            }
        }
    }
}
