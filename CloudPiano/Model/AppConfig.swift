import Foundation
import Combine

/// 全局持久化配置（UserDefaults + ObservableObject 响应式更新）
final class AppConfig: ObservableObject {
    static let shared = AppConfig()
    private let ud = UserDefaults.standard

    // 播放参数
    @Published var speed: Float { didSet { ud.set(speed, forKey: "speed") } }
    @Published var pressMode: Int { didSet { ud.set(pressMode, forKey: "pressMode") } }          // 0 点按 1 齐按 2 长按
    @Published var pressMs: Int { didSet { ud.set(pressMs, forKey: "pressMs") } }                // 15..120ms 默认 40ms
    @Published var strumMs: Int { didSet { ud.set(strumMs, forKey: "strumMs") } }                // 0..18ms 和弦错峰
    @Published var humanize: Bool { didSet { ud.set(humanize, forKey: "humanize") } }            // 拟人微抖（力度+微时序）
    @Published var multiFinger: Bool { didSet { ud.set(multiFinger, forKey: "multiFinger") } }   // 多指和弦
    @Published var transpose: Bool { didSet { ud.set(transpose, forKey: "transpose") } }         // 升八度 (+12)
    @Published var latencyMs: Int { didSet { ud.set(latencyMs, forKey: "latencyMs") } }          // -80..150ms
    @Published var playMode: Int { didSet { ud.set(playMode, forKey: "playMode") } }             // 0 播完停 1 单曲 2 列表 3 随机
    @Published var countdownMs: Int { didSet { ud.set(countdownMs, forKey: "countdownMs") } }    // 0 / 1500 / 3000

    // MIDI 通道参数
    @Published var midiChannel: Int { didSet { ud.set(midiChannel, forKey: "midiChannel") } }    // 0..15 (界面显示 1..16)
    @Published var midiVelocity: Int { didSet { ud.set(midiVelocity, forKey: "midiVelocity") } } // 30..127 默认 96
    @Published var selectedMidiTargetId: Int32 { didSet { ud.set(Int(selectedMidiTargetId), forKey: "selectedMidiTargetId") } } // 0 = 广播至虚拟源 + 全部目标
    @Published var keepAliveInBackground: Bool { didSet { ud.set(keepAliveInBackground, forKey: "keepAliveInBackground") } }
    @Published var localPreviewAudio: Bool { didSet { ud.set(localPreviewAudio, forKey: "localPreviewAudio") } }

    // 外观与曲库
    @Published var glassTheme: Int { didSet { ud.set(glassTheme, forKey: "glassTheme") } }       // 0..7
    @Published var glassAlpha: Float { didSet { ud.set(glassAlpha, forKey: "glassAlpha") } }     // 0.55..0.94
    @Published var activeKeys: Int { didSet { ud.set(activeKeys, forKey: "activeKeys") } }       // 88 / 36 / 21 / 15
    @Published var ossAuto: Bool { didSet { ud.set(ossAuto, forKey: "ossAuto") } }
    @Published var libVersion: String { didSet { ud.set(libVersion, forKey: "libVersion") } }
    @Published var lastSongId: String { didSet { ud.set(lastSongId, forKey: "lastSongId") } }
    @Published var sortMode: Int { didSet { ud.set(sortMode, forKey: "sortMode") } }
    @Published var sortAsc: Bool { didSet { ud.set(sortAsc, forKey: "sortAsc") } }
    @Published var libKeyFilter: Int { didSet { ud.set(libKeyFilter, forKey: "libKeyFilter") } }
    @Published var libCategory: Int { didSet { ud.set(libCategory, forKey: "libCategory") } }

    private init() {
        self.speed = ud.object(forKey: "speed") as? Float ?? 1.0
        self.pressMode = ud.object(forKey: "pressMode") as? Int ?? 2 // MIDI 下默认长按最还原延音
        self.pressMs = ud.object(forKey: "pressMs") as? Int ?? 40
        self.strumMs = ud.object(forKey: "strumMs") as? Int ?? 0
        self.humanize = ud.object(forKey: "humanize") as? Bool ?? false
        self.multiFinger = ud.object(forKey: "multiFinger") as? Bool ?? true
        self.transpose = ud.object(forKey: "transpose") as? Bool ?? false
        self.latencyMs = ud.object(forKey: "latencyMs") as? Int ?? 0
        self.playMode = ud.object(forKey: "playMode") as? Int ?? 0
        self.countdownMs = ud.object(forKey: "countdownMs") as? Int ?? 0

        self.midiChannel = ud.object(forKey: "midiChannel") as? Int ?? 0
        self.midiVelocity = ud.object(forKey: "midiVelocity") as? Int ?? 96
        self.selectedMidiTargetId = Int32(ud.object(forKey: "selectedMidiTargetId") as? Int ?? 0)
        self.keepAliveInBackground = ud.object(forKey: "keepAliveInBackground") as? Bool ?? true
        self.localPreviewAudio = ud.object(forKey: "localPreviewAudio") as? Bool ?? false

        self.glassTheme = ud.object(forKey: "glassTheme") as? Int ?? 0
        self.glassAlpha = ud.object(forKey: "glassAlpha") as? Float ?? 0.82
        self.activeKeys = ud.object(forKey: "activeKeys") as? Int ?? 88
        self.ossAuto = ud.object(forKey: "ossAuto") as? Bool ?? true
        self.libVersion = ud.string(forKey: "libVersion") ?? ""
        self.lastSongId = ud.string(forKey: "lastSongId") ?? ""
        self.sortMode = ud.object(forKey: "sortMode") as? Int ?? 0
        self.sortAsc = ud.object(forKey: "sortAsc") as? Bool ?? false
        self.libKeyFilter = ud.object(forKey: "libKeyFilter") as? Int ?? 0
        self.libCategory = ud.object(forKey: "libCategory") as? Int ?? 0
    }
}
