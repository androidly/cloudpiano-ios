import Foundation
import CoreMIDI
import AVFoundation
import Combine

/// 系统发现的 MIDI 输出目标端口（如目标钢琴 App 的虚拟 MIDI 入口、网络 MIDI、蓝牙 MIDI 等）
struct MidiDestinationInfo: Identifiable, Hashable {
    let id: Int32           // kMIDIPropertyUniqueID
    let endpoint: MIDIEndpointRef
    let name: String
    let isNetworkOrVirtual: Bool
}

/// CoreMIDI 输出与后台保活引擎（非越狱原生方案）：
/// 1. 创建虚拟 MIDI 输出源 "CloudPiano MIDI"，让任意支持 CoreMIDI 的钢琴 App 直接接收音符；
/// 2. 同时枚举所有系统 MIDI Destination，支持「广播至虚拟源 + 全部目标」或「定向发送给指定钢琴 App」；
/// 3. 自动管理每个音符的非阻塞定时 Note Off、同音连击先行 Note Off、以及暂停/停止时的 All Notes Off (CC 123)；
/// 4. 通过 AVAudioSession(.playback, options: [.mixWithOthers]) + 静音节点在后台保活，切到钢琴 App 时持续稳定演奏且不抢占声音。
final class MidiEngine: ObservableObject {
    static let shared = MidiEngine()

    @Published private(set) var virtualSourceReady = false
    @Published private(set) var destinations: [MidiDestinationInfo] = []
    @Published private(set) var backgroundAlive = false
    @Published private(set) var activePitches: Set<Int> = []
    @Published private(set) var lastError: String? = nil

    private var client: MIDIClientRef = 0
    private var outPort: MIDIPortRef = 0
    private var virtualSource: MIDIEndpointRef = 0

    private let midiQueue = DispatchQueue(label: "com.db.cloudpiano.midi", qos: .userInteractive)
    private var noteOffTimers: [UInt8: DispatchWorkItem] = [:]
    private var activeMidiNotes: Set<UInt8> = []
    private var currentActivePitches: Set<Int> = []
    private var uiFlushScheduled = false

    // 后台保活 + 可选本地试听合成器
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private let synthLock = NSLock()
    private var synthVoices: [UInt8: SynthVoice] = [:]
    private var sampleRate: Double = 44100.0

    private struct SynthVoice {
        var phase: Double
        var phaseInc: Double
        var env: Double
        var releasing: Bool
    }

    private init() {
        setupCoreMIDI()
    }

    // MARK: - CoreMIDI 初始化与端口发现

    private func setupCoreMIDI() {
        let status = MIDIClientCreateWithBlock("CloudPianoClient" as CFString, &client) { [weak self] notifPtr in
            let msgID = notifPtr.pointee.messageID
            if msgID == .msgSetupChanged || msgID == .msgObjectAdded || msgID == .msgObjectRemoved {
                DispatchQueue.main.async {
                    self?.refreshDestinations()
                }
            }
        }
        guard status == noErr else {
            lastError = "CoreMIDI 客户端初始化失败 (\(status))"
            return
        }

        let portStatus = MIDIOutputPortCreate(client, "CloudPianoOut" as CFString, &outPort)
        if portStatus != noErr {
            lastError = "MIDI 输出端口创建失败 (\(portStatus))"
        }

        let srcStatus = MIDISourceCreate(client, "CloudPiano MIDI" as CFString, &virtualSource)
        if srcStatus == noErr {
            MIDIObjectSetIntegerProperty(virtualSource, kMIDIPropertyUniqueID, 0x43504D49) // 'CPMI'
            DispatchQueue.main.async {
                self.virtualSourceReady = true
            }
        } else {
            lastError = "虚拟 MIDI 源创建失败 (\(srcStatus))"
        }

        refreshDestinations()
    }

    func refreshDestinations() {
        let count = MIDIGetNumberOfDestinations()
        var list: [MidiDestinationInfo] = []
        for i in 0..<count {
            let ep = MIDIGetDestination(i)
            guard ep != 0 else { continue }
            var uid: Int32 = 0
            MIDIObjectGetIntegerProperty(ep, kMIDIPropertyUniqueID, &uid)
            let name = endpointDisplayName(ep)
            // 排除自己（防止环回）
            if name == "CloudPiano MIDI" || uid == 0x43504D49 { continue }
            list.append(MidiDestinationInfo(
                id: uid == 0 ? Int32(i + 1) : uid,
                endpoint: ep,
                name: name.isEmpty ? "MIDI 目标 #\(i + 1)" : name,
                isNetworkOrVirtual: true
            ))
        }
        destinations = list
        // 若用户曾选定的端口已消失，自动回落为广播模式 (0)
        let sel = AppConfig.shared.selectedMidiTargetId
        if sel != 0 && !list.contains(where: { $0.id == sel }) {
            AppConfig.shared.selectedMidiTargetId = 0
        }
    }

    private func endpointDisplayName(_ ep: MIDIEndpointRef) -> String {
        var cfName: Unmanaged<CFString>?
        if MIDIObjectGetStringProperty(ep, kMIDIPropertyDisplayName, &cfName) == noErr,
           let s = cfName?.takeRetainedValue() as String?, !s.isEmpty {
            return s
        }
        if MIDIObjectGetStringProperty(ep, kMIDIPropertyName, &cfName) == noErr,
           let s = cfName?.takeRetainedValue() as String?, !s.isEmpty {
            return s
        }
        return ""
    }

    var currentTargetSummary: String {
        let sel = AppConfig.shared.selectedMidiTargetId
        if sel == 0 {
            if destinations.isEmpty {
                return virtualSourceReady ? "虚拟 MIDI 源（等待钢琴 App 连接）" : "MIDI 未就绪"
            }
            return "虚拟源 + 全部 \(destinations.count) 个目标"
        }
        if let hit = destinations.first(where: { $0.id == sel }) {
            return hit.name
        }
        return "虚拟 MIDI 源"
    }

    // MARK: - 后台保活与轻量试听音源

    /// 启动静音保活音频会话（.mixWithOthers 不打断钢琴 App 发声），切后台后 MIDI 仍精准持续输出
    func ensureBackgroundAudioActive() {
        let cfg = AppConfig.shared
        guard cfg.keepAliveInBackground || cfg.localPreviewAudio else { return }
        if audioEngine?.isRunning == true { return }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let engine = AVAudioEngine()
            let format = engine.outputNode.inputFormat(forBus: 0)
            sampleRate = format.sampleRate > 0 ? format.sampleRate : 44100.0
            let sr = sampleRate

            let node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
                guard let self = self else { return noErr }
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                let playLocal = AppConfig.shared.localPreviewAudio

                if !playLocal {
                    for buf in abl {
                        if let ptr = buf.mData {
                            memset(ptr, 0, Int(buf.mDataByteSize))
                        }
                    }
                    return noErr
                }

                self.synthLock.lock()
                var voices = self.synthVoices
                self.synthLock.unlock()

                if voices.isEmpty {
                    for buf in abl {
                        if let ptr = buf.mData {
                            memset(ptr, 0, Int(buf.mDataByteSize))
                        }
                    }
                    return noErr
                }

                let nFrames = Int(frameCount)
                var mono = [Float](repeating: 0, count: nFrames)
                var deadKeys: [UInt8] = []
                let decayFast = exp(-1.0 / (0.08 * sr))
                let decayHold = exp(-1.0 / (1.4 * sr))

                for (note, var v) in voices {
                    for f in 0..<nFrames {
                        // 基频 + 二次泛音模拟柔和电钢音色
                        let s = sin(v.phase) + 0.25 * sin(v.phase * 2.0)
                        mono[f] += Float(s * v.env * 0.14)
                        v.phase += v.phaseInc
                        if v.phase > 2.0 * .pi { v.phase -= 2.0 * .pi }
                        v.env *= v.releasing ? decayFast : decayHold
                    }
                    if v.env < 0.0005 {
                        deadKeys.append(note)
                    } else {
                        voices[note] = v
                    }
                }
                for k in deadKeys { voices.removeValue(forKey: k) }

                self.synthLock.lock()
                // 合并回写：保留新触发的 voice，更新已衰减的
                for (k, v) in voices {
                    if self.synthVoices[k] != nil { self.synthVoices[k] = v }
                }
                for k in deadKeys {
                    if let cur = self.synthVoices[k], cur.env < 0.001 {
                        self.synthVoices.removeValue(forKey: k)
                    }
                }
                self.synthLock.unlock()

                for buf in abl {
                    guard let ptr = buf.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    for f in 0..<nFrames {
                        ptr[f] = max(-0.85, min(0.85, mono[f]))
                    }
                }
                return noErr
            }

            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 1.0
            try engine.start()

            self.sourceNode = node
            self.audioEngine = engine
            DispatchQueue.main.async {
                self.backgroundAlive = true
            }
        } catch {
            DispatchQueue.main.async {
                self.lastError = "音频会话启动失败：\(error.localizedDescription)"
            }
        }
    }

    func stopBackgroundAudioIfIdle() {
        guard !AppConfig.shared.localPreviewAudio else { return }
        audioEngine?.stop()
        audioEngine = nil
        sourceNode = nil
        DispatchQueue.main.async {
            self.backgroundAlive = false
        }
    }

    // MARK: - 发送 MIDI 音符批次（非阻塞定时 Note Off + 和弦错峰 + 拟人微抖）

    /// pitches88: 0..87 (对应 88 键 A0..C8 -> MIDI 21..108)
    func playBatch(pitches88: [Int], durationMs: Int, strumMs: Int, velocity: Int, channel: Int, humanize: Bool) {
        guard !pitches88.isEmpty else { return }
        let ch = UInt8(min(max(channel, 0), 15))
        let baseVel = min(max(velocity, 1), 127)
        let baseDur = min(max(durationMs, 15), 3500)
        let stepStrum = min(max(strumMs, 0), 30)

        midiQueue.async { [weak self] in
            guard let self = self else { return }
            for (idx, p88) in pitches88.enumerated() {
                guard (0...87).contains(p88) else { continue }
                let midiNote = UInt8(p88 + 21) // A0 = 21, C4 = 60, C8 = 108
                let velJitter = humanize ? Int.random(in: -8...8) : 0
                let vel = UInt8(min(max(baseVel + velJitter, 16), 127))
                let durJitter = humanize ? Int.random(in: -5...6) : 0
                let dur = max(15, baseDur + durJitter)
                let delayMs = idx * stepStrum + (humanize && idx > 0 ? Int.random(in: 0...3) : 0)

                if delayMs <= 0 {
                    self.triggerNoteLocked(pitch88: p88, note: midiNote, velocity: vel, channel: ch, durationMs: dur)
                } else {
                    self.midiQueue.asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
                        self?.triggerNoteLocked(pitch88: p88, note: midiNote, velocity: vel, channel: ch, durationMs: dur)
                    }
                }
            }
        }
    }

    /// 供界面测试按钮或手动点按琴键调用
    func testNote(pitch88: Int) {
        let cfg = AppConfig.shared
        ensureBackgroundAudioActive()
        playBatch(
            pitches88: [pitch88],
            durationMs: max(120, cfg.pressMs),
            strumMs: 0,
            velocity: cfg.midiVelocity,
            channel: cfg.midiChannel,
            humanize: false
        )
    }

    /// 暂停或停止时立即释放全部音符并发送 All Notes Off (CC 123) + All Sound Off (CC 120)
    func allNotesOff() {
        let ch = UInt8(min(max(AppConfig.shared.midiChannel, 0), 15))
        midiQueue.async { [weak self] in
            guard let self = self else { return }
            for (_, item) in self.noteOffTimers { item.cancel() }
            self.noteOffTimers.removeAll()

            for note in self.activeMidiNotes {
                self.sendRaw3(0x80 | ch, note, 0)
            }
            self.activeMidiNotes.removeAll()
            self.currentActivePitches.removeAll()
            self.scheduleActivePitchesUI()

            // Standard MIDI All Notes Off (CC 123) & All Sound Off (CC 120)
            self.sendRaw3(0xB0 | ch, 123, 0)
            self.sendRaw3(0xB0 | ch, 120, 0)

            self.synthLock.lock()
            for key in self.synthVoices.keys {
                self.synthVoices[key]?.releasing = true
            }
            self.synthLock.unlock()
        }
    }

    private func triggerNoteLocked(pitch88: Int, note: UInt8, velocity: UInt8, channel: UInt8, durationMs: Int) {
        // 同音连击：先立即发送旧音的 Note Off，避免钢琴 App 吞音或挂音
        if let oldTimer = noteOffTimers[note] {
            oldTimer.cancel()
            noteOffTimers.removeValue(forKey: note)
        }
        if activeMidiNotes.contains(note) {
            sendRaw3(0x80 | channel, note, 0)
        }

        // Note On
        sendRaw3(0x90 | channel, note, velocity)
        activeMidiNotes.insert(note)
        currentActivePitches.insert(pitch88)
        scheduleActivePitchesUI()

        if AppConfig.shared.localPreviewAudio {
            let freq = 440.0 * pow(2.0, (Double(note) - 69.0) / 12.0)
            let v = SynthVoice(
                phase: 0,
                phaseInc: 2.0 * .pi * freq / max(sampleRate, 8000.0),
                env: Double(velocity) / 127.0,
                releasing: false
            )
            synthLock.lock()
            synthVoices[note] = v
            synthLock.unlock()
        }

        // 计划非阻塞 Note Off
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.noteOffTimers.removeValue(forKey: note)
            self.activeMidiNotes.remove(note)
            self.currentActivePitches.remove(pitch88)
            self.sendRaw3(0x80 | channel, note, 0)
            self.scheduleActivePitchesUI()

            self.synthLock.lock()
            self.synthVoices[note]?.releasing = true
            self.synthLock.unlock()
        }
        noteOffTimers[note] = work
        midiQueue.asyncAfter(deadline: .now() + .milliseconds(durationMs), execute: work)
    }

    private func sendRaw3(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) {
        var packetList = MIDIPacketList()
        let packet = MIDIPacketListInit(&packetList)
        let bytes: [UInt8] = [status, d1, d2]
        _ = MIDIPacketListAdd(&packetList, MemoryLayout<MIDIPacketList>.size, packet, 0, 3, bytes)

        let sel = AppConfig.shared.selectedMidiTargetId
        if sel == 0 {
            if virtualSource != 0 {
                MIDIReceived(virtualSource, &packetList)
            }
            if outPort != 0 {
                let count = MIDIGetNumberOfDestinations()
                for i in 0..<count {
                    let ep = MIDIGetDestination(i)
                    guard ep != 0 else { continue }
                    var uid: Int32 = 0
                    MIDIObjectGetIntegerProperty(ep, kMIDIPropertyUniqueID, &uid)
                    if uid == 0x43504D49 { continue }
                    MIDISend(outPort, ep, &packetList)
                }
            }
        } else {
            if outPort != 0, let target = destinations.first(where: { $0.id == sel }) {
                MIDISend(outPort, target.endpoint, &packetList)
            } else if virtualSource != 0 {
                MIDIReceived(virtualSource, &packetList)
            }
        }
    }

    private func scheduleActivePitchesUI() {
        if uiFlushScheduled { return }
        uiFlushScheduled = true
        let snap = currentActivePitches
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
            guard let self = self else { return }
            self.midiQueue.async {
                let latest = self.currentActivePitches
                self.uiFlushScheduled = false
                DispatchQueue.main.async {
                    self.activePitches = latest.isEmpty ? snap : latest
                }
            }
        }
    }
}
