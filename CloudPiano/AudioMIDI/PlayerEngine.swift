import Foundation
import MediaPlayer
import Combine

/// 播放器引擎（完整复刻 Android Player.kt，底层对接 C 高精度调度器 + CoreMIDI 输出 + 锁屏/控制中心控制）
final class PlayerEngine: ObservableObject {
    static let shared = PlayerEngine()

    enum State: Equatable {
        case idle, ready, countdown, playing, paused
    }

    static let modeStop = 0
    static let modeSingle = 1
    static let modeList = 2
    static let modeShuffle = 3

    @Published var allSongs: [Song] = []
    @Published var loadingLibrary = true
    @Published var state: State = .idle
    @Published var playing = false
    @Published var progress: Double = 0
    @Published var currentMs: Int64 = 0
    @Published var totalMs: Int64 = 0
    @Published var song: Song? = nil
    @Published var noteTotal: Int = 0
    @Published var countdownSec: Int = 0
    @Published var error: String? = nil
    @Published var queue: [Song] = []

    private var manualAddedIds: Set<String> = []
    private var queueIndex: Int = -1
    private var loadGen: Int = 0
    private var countdownTimer: Timer?

    // 8 曲 LRU 解码缓存
    private var evCache: [String: ScoreEvents] = [:]
    private var evCacheOrder: [String] = []
    private let cacheLock = NSLock()

    // 原生 C 调度器句柄与当前曲谱
    private let worker = DispatchQueue(label: "com.db.cloudpiano.player", qos: .userInitiated)
    private var schedPtr: OpaquePointer? = nil
    private var activeEvents: ScoreEvents? = nil
    private var currentIdx: Int = 0
    private var lastUiUpdateAt: TimeInterval = 0

    private init() {
        setupRemoteCommands()
    }

    // MARK: - 曲库加载与队列管理

    deinit {
        // 兜底：确保倒计时定时器与 C 调度线程都在实例释放前停掉。
        // 正常路径由 stop()/play() 负责，这里防的是异常销毁顺序导致的悬垂回调。
        countdownTimer?.invalidate()
        countdownTimer = nil
        stopNativeSync()
    }

    func loadLibrary() {
        loadingLibrary = true
        worker.async { [weak self] in
            let loaded = ScoreLib.shared.loadIndex()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.allSongs = loaded
                self.loadingLibrary = false
                self.syncDefaultQueueForKeys(AppConfig.shared.activeKeys)
                self.restoreLastSongIfNeeded()
            }
        }
    }

    func replaceLibrary(_ songs: [Song]) {
        allSongs = songs
        syncDefaultQueueForKeys(AppConfig.shared.activeKeys)
        restoreLastSongIfNeeded()
    }

    func syncDefaultQueueForKeys(_ keys: Int, clearManual: Bool = false) {
        AppConfig.shared.activeKeys = keys
        if clearManual { manualAddedIds.removeAll() }
        guard !allSongs.isEmpty else { queue = []; return }
        let manual = manualAddedIds.isEmpty ? [] : allSongs.filter { manualAddedIds.contains($0.id) && $0.keys != keys }
        let matched = allSongs.filter { $0.keys == keys }
        let combined = manual + (matched.isEmpty ? allSongs : matched)
        queue = combined
        if let cur = song {
            queueIndex = combined.firstIndex(where: { $0.id == cur.id }) ?? -1
        }
    }

    @discardableResult
    func addToQueue(_ s: Song) -> Bool {
        manualAddedIds.insert(s.id)
        if queue.contains(where: { $0.id == s.id }) { return false }
        queue.insert(s, at: 0)
        if let cur = song {
            queueIndex = queue.firstIndex(where: { $0.id == cur.id }) ?? -1
        }
        return true
    }

    func removeFromQueue(_ s: Song) {
        manualAddedIds.remove(s.id)
        queue.removeAll { $0.id == s.id }
        if let cur = song {
            queueIndex = queue.firstIndex(where: { $0.id == cur.id }) ?? -1
        }
    }

    private func restoreLastSongIfNeeded() {
        guard song == nil, !allSongs.isEmpty else { return }
        let lastId = AppConfig.shared.lastSongId
        if !lastId.isEmpty, let found = allSongs.first(where: { $0.id == lastId }) {
            select(found, autoPlay: false)
        } else if let first = queue.first {
            select(first, autoPlay: false)
        }
    }

    private func cacheKey(for s: Song) -> String {
        let c = AppConfig.shared
        return "\(s.id)|\(String(format: "%.3f", c.speed))|\(c.transpose)|\(c.multiFinger)"
    }

    private func getCached(_ key: String) -> ScoreEvents? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return evCache[key]
    }

    private func putCached(_ key: String, _ ev: ScoreEvents) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        evCache[key] = ev
        evCacheOrder.removeAll { $0 == key }
        evCacheOrder.append(key)
        if evCacheOrder.count > 8 {
            let oldest = evCacheOrder.removeFirst()
            evCache.removeValue(forKey: oldest)
        }
    }

    // MARK: - 选曲与播放控制

    func select(_ s: Song, autoPlay: Bool = false) {
        loadGen += 1
        let gen = loadGen

        if let at = queue.firstIndex(where: { $0.id == s.id }) {
            queueIndex = at
        }

        cancelCountdown()
        song = s
        let sp = max(0.25, Double(AppConfig.shared.speed))
        totalMs = max(1, Int64(Double(s.durMs) / sp))
        currentMs = 0
        progress = 0
        currentIdx = 0
        error = nil
        state = .ready
        playing = false
        AppConfig.shared.lastSongId = s.id
        updateNowPlaying()

        let key = cacheKey(for: s)
        if let hit = getCached(key) {
            activeEvents = hit
            noteTotal = hit.notes
            totalMs = max(1, Int64(hit.totalMs))
            worker.async { [weak self] in
                guard let self = self else { return }
                self.stopNativeSync()
                MidiEngine.shared.allNotesOff()
                DispatchQueue.main.async {
                    guard self.loadGen == gen else { return }
                    if autoPlay { self.play() }
                }
                self.prewarmNeighbors()
            }
            return
        }

        let cfgSpeed = AppConfig.shared.speed
        let cfgTrans = AppConfig.shared.transpose
        let cfgMulti = AppConfig.shared.multiFinger

        worker.async { [weak self] in
            guard let self = self else { return }
            self.stopNativeSync()
            MidiEngine.shared.allNotesOff()
            let (ev, err) = ScoreLib.shared.events(for: s, speed: cfgSpeed, transpose: cfgTrans, multiFinger: cfgMulti)
            DispatchQueue.main.async {
                guard self.loadGen == gen else { return }
                guard let ev = ev, ev.count > 0 else {
                    self.error = err ?? "曲谱解析失败"
                    return
                }
                self.putCached(key, ev)
                self.activeEvents = ev
                self.noteTotal = ev.notes
                self.totalMs = max(1, Int64(ev.totalMs))
                self.updateNowPlaying()
                if autoPlay { self.play() }
            }
            self.prewarmNeighbors()
        }
    }

    private func prewarmNeighbors() {
        let q = queue
        guard q.count >= 2, queueIndex >= 0, queueIndex < q.count else { return }
        let nextSong = q[(queueIndex + 1) % q.count]
        let prevSong = q[(queueIndex - 1 + q.count) % q.count]
        let sp = AppConfig.shared.speed
        let tr = AppConfig.shared.transpose
        let mf = AppConfig.shared.multiFinger
        for target in [nextSong, prevSong] {
            let k = cacheKey(for: target)
            if getCached(k) == nil {
                let (ev, _) = ScoreLib.shared.events(for: target, speed: sp, transpose: tr, multiFinger: mf)
                if let ev = ev, ev.count > 0 { putCached(k, ev) }
            }
        }
    }

    func play() {
        guard let cur = song else {
            error = "请先选择曲目"
            return
        }
        guard let ev = activeEvents ?? getCached(cacheKey(for: cur)) else {
            select(cur, autoPlay: true)
            return
        }
        activeEvents = ev
        MidiEngine.shared.ensureBackgroundAudioActive()

        if currentIdx >= ev.count {
            currentIdx = 0
            currentMs = 0
            progress = 0
        }

        let cd = AppConfig.shared.countdownMs
        if cd > 0 && state == .ready && currentIdx == 0 {
            startCountdown(ms: cd)
            return
        }
        launchNative(from: currentIdx)
    }

    private func startCountdown(ms: Int) {
        cancelCountdown()
        worker.async { [weak self] in self?.stopNativeSync() }
        state = .countdown
        playing = true
        let endAt = Date().timeIntervalSince1970 + Double(ms) / 1000.0
        countdownSec = max(1, Int(ceil(Double(ms) / 1000.0)))
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            if self.state != .countdown { timer.invalidate(); return }
            let left = endAt - Date().timeIntervalSince1970
            if left <= 0 {
                timer.invalidate()
                self.countdownTimer = nil
                self.countdownSec = 0
                self.launchNative(from: self.currentIdx)
            } else {
                self.countdownSec = max(1, Int(ceil(left)))
            }
        }
    }

    private func launchNative(from startIndex: Int) {
        cancelCountdown()
        guard let ev = activeEvents, ev.count > 0 else { return }
        let gen = loadGen
        let clamped = min(max(startIndex, 0), ev.count - 1)
        currentIdx = clamped
        lastUiUpdateAt = 0
        error = nil
        state = .playing
        playing = true
        updateNowPlaying()

        let latencyUs = Int64(AppConfig.shared.latencyMs) * 1000

        worker.async { [weak self] in
            guard let self = self else { return }
            // 指针在确认 self 强持有之后再取，避免把可能已释放的实例指针交给 C 调度线程
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            self.stopNativeSync()
            guard self.loadGen == gen else { return }

            let ptr: OpaquePointer? = ev.tUs.withUnsafeBufferPointer { tBuf in
                ev.packs.withUnsafeBufferPointer { pBuf in
                    ev.holdUs.withUnsafeBufferPointer { hBuf in
                        cp_sched_create(tBuf.baseAddress, pBuf.baseAddress, hBuf.baseAddress, Int32(ev.count))
                    }
                }
            }
            guard let sched = ptr else {
                DispatchQueue.main.async {
                    self.error = "原生调度器创建失败"
                    self.state = .ready
                    self.playing = false
                }
                return
            }
            self.schedPtr = sched
            let ok = cp_sched_start_from(sched, { idx, pack, holdUs, userCtx in
                guard let userCtx = userCtx else { return }
                let eng = Unmanaged<PlayerEngine>.fromOpaque(userCtx).takeUnretainedValue()
                eng.handleNativeBatch(idx: Int(idx), pack: pack, holdUs: holdUs)
            }, selfPtr, latencyUs, Int32(clamped))

            if ok == 0 {
                self.stopNativeSync()
                DispatchQueue.main.async {
                    self.error = "调度线程启动失败"
                    self.state = .ready
                    self.playing = false
                }
            }
        }
    }

    private func handleNativeBatch(idx: Int, pack: UInt64, holdUs: Int64) {
        if idx < 0 {
            DispatchQueue.main.async { [weak self] in
                self?.onTrackFinished()
            }
            return
        }
        currentIdx = idx + 1
        dispatchMidi(pack: pack, holdUs: holdUs)

        let now = Date().timeIntervalSince1970
        if now - lastUiUpdateAt > 0.08 || (activeEvents != nil && idx == activeEvents!.count - 1) {
            lastUiUpdateAt = now
            if let ev = activeEvents, idx < ev.tUs.count {
                let tMs = ev.tUs[idx] / 1000
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    let tot = max(1, self.totalMs)
                    self.currentMs = min(max(tMs, 0), tot)
                    self.progress = min(max(Double(tMs) / Double(tot), 0), 1)
                }
            }
        }
    }

    private func dispatchMidi(pack: UInt64, holdUs: Int64) {
        var pitches: [Int] = []
        pitches.reserveCapacity(9)
        for i in 0..<9 {
            let v = (pack >> UInt64(7 * i)) & 0x7F
            if v == 0 { break }
            let p = Int(v - 1)
            if (0...87).contains(p) { pitches.append(p) }
        }
        guard !pitches.isEmpty else { return }

        let cfg = AppConfig.shared
        let pressMode = cfg.pressMode
        let basePress = min(max(cfg.pressMs, 15), 120)
        let durMs: Int
        if pressMode == 2 {
            // 长按模式：按音符间隔自然延音，略留 15ms 呼吸间隔避免同音粘连
            let rawHold = Int(holdUs / 1000)
            durMs = min(max(rawHold - 15, max(basePress, 40)), 3000)
        } else {
            durMs = basePress
        }
        let strum = (pressMode == 1) ? 0 : min(max(cfg.strumMs, 0), 18)
        MidiEngine.shared.playBatch(
            pitches88: pitches,
            durationMs: durMs,
            strumMs: strum,
            velocity: cfg.midiVelocity,
            channel: cfg.midiChannel,
            humanize: cfg.humanize
        )
    }

    private func onTrackFinished() {
        guard state == .playing else { return }
        cancelCountdown()
        worker.async { [weak self] in self?.stopNativeSync() }
        progress = 1
        currentMs = totalMs
        if let ev = activeEvents { currentIdx = ev.count }

        switch AppConfig.shared.playMode {
        case Self.modeSingle:
            currentIdx = 0
            currentMs = 0
            progress = 0
            launchNative(from: 0)
        case Self.modeList:
            if !queue.isEmpty {
                next(autoPlay: true)
            } else {
                state = .ready
                playing = false
                updateNowPlaying()
            }
        case Self.modeShuffle:
            if queue.count > 1 {
                var nxt = Int.random(in: 0..<queue.count)
                if nxt == queueIndex { nxt = (queueIndex + 1) % queue.count }
                playAt(nxt, autoPlay: true)
            } else if queue.count == 1 {
                currentIdx = 0
                launchNative(from: 0)
            } else {
                state = .ready
                playing = false
                updateNowPlaying()
            }
        default:
            state = .ready
            playing = false
            MidiEngine.shared.allNotesOff()
            updateNowPlaying()
        }
    }

    func pause() {
        cancelCountdown()
        loadGen += 1
        state = (song != nullOrNil) ? .paused : .idle
        playing = false
        updateNowPlaying()
        worker.async { [weak self] in
            self?.stopNativeSync()
            MidiEngine.shared.allNotesOff()
        }
    }

    private var nullOrNil: Song? { nil }

    func stop() {
        cancelCountdown()
        loadGen += 1
        currentIdx = 0
        currentMs = 0
        progress = 0
        playing = false
        state = (song != nil) ? .ready : .idle
        updateNowPlaying()
        worker.async { [weak self] in
            self?.stopNativeSync()
            MidiEngine.shared.allNotesOff()
        }
    }

    func toggle() {
        if state == .playing || state == .countdown {
            pause()
        } else {
            play()
        }
    }

    func seek(to fraction: Double) {
        guard let ev = activeEvents else { return }
        let f = min(max(fraction, 0), 1)
        let targetUs = Int64(f * Double(totalMs) * 1000.0)
        let idx = findIndex(ev.tUs, targetUs: targetUs)
        currentIdx = idx
        currentMs = Int64(f * Double(totalMs))
        progress = f
        if state == .playing {
            MidiEngine.shared.allNotesOff()
            launchNative(from: idx)
        } else if state == .ready && f > 0 {
            state = .paused
        }
        updateNowPlaying()
    }

    func onParamsChanged() {
        guard let cur = song else { return }
        let wasPlaying = (state == .playing)
        let frac = progress
        loadGen += 1
        let gen = loadGen
        let sp = AppConfig.shared.speed
        let tr = AppConfig.shared.transpose
        let mf = AppConfig.shared.multiFinger

        worker.async { [weak self] in
            guard let self = self else { return }
            self.stopNativeSync()
            MidiEngine.shared.allNotesOff()
            let (ev, _) = ScoreLib.shared.events(for: cur, speed: sp, transpose: tr, multiFinger: mf)
            guard let ev = ev, ev.count > 0 else { return }
            let targetUs = Int64(frac * Double(ev.totalMs) * 1000.0)
            let idx = self.findIndex(ev.tUs, targetUs: targetUs)
            DispatchQueue.main.async {
                guard self.loadGen == gen else { return }
                self.putCached(self.cacheKey(for: cur), ev)
                self.activeEvents = ev
                self.totalMs = max(1, Int64(ev.totalMs))
                self.currentMs = Int64(frac * Double(self.totalMs))
                self.progress = frac
                self.currentIdx = idx
                if wasPlaying { self.launchNative(from: idx) }
            }
        }
    }

    func playAt(_ index: Int, autoPlay: Bool = false) {
        guard !queue.isEmpty else { return }
        let clamped = min(max(index, 0), queue.count - 1)
        queueIndex = clamped
        select(queue[clamped], autoPlay: autoPlay)
    }

    func next(autoPlay: Bool? = nil) {
        guard !queue.isEmpty else { return }
        let shouldAuto = autoPlay ?? (state == .playing)
        let target: Int
        if AppConfig.shared.playMode == Self.modeShuffle && queue.count > 1 {
            var r = Int.random(in: 0..<queue.count)
            if r == queueIndex { r = (queueIndex + 1) % queue.count }
            target = r
        } else {
            target = (queueIndex + 1 + queue.count) % queue.count
        }
        playAt(target, autoPlay: shouldAuto)
    }

    func prev(autoPlay: Bool? = nil) {
        guard !queue.isEmpty else { return }
        let shouldAuto = autoPlay ?? (state == .playing)
        let target = (queueIndex - 1 + queue.count) % queue.count
        playAt(target, autoPlay: shouldAuto)
    }

    @discardableResult
    func cyclePlayMode() -> Int {
        let nxt = (AppConfig.shared.playMode + 1) % 4
        AppConfig.shared.playMode = nxt
        return nxt
    }

    static func playModeLabel(_ mode: Int) -> String {
        switch mode {
        case modeSingle: return "单曲循环"
        case modeList: return "列表循环"
        case modeShuffle: return "随机播放"
        default: return "播完停止"
        }
    }

    static func playModeSymbol(_ mode: Int) -> String {
        switch mode {
        case modeSingle: return "repeat.1"
        case modeList: return "repeat"
        case modeShuffle: return "shuffle"
        default: return "arrow.right.to.line"
        }
    }

    static func formatMs(_ ms: Int64) -> String {
        let sec = max(0, Int(ms / 1000))
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }

    private func findIndex(_ tUs: [Int64], targetUs: Int64) -> Int {
        guard !tUs.isEmpty else { return 0 }
        var lo = 0
        var hi = tUs.count - 1
        while lo < hi {
            let mid = (lo + hi) >> 1
            if tUs[mid] < targetUs { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownSec = 0
    }

    private func stopNativeSync() {
        if let p = schedPtr {
            schedPtr = nil
            cp_sched_stop(p)
            cp_sched_free(p)
        }
    }

    // MARK: - 锁屏与控制中心控制（切到钢琴 App 时可下拉控制中心暂停/切歌）

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.next(autoPlay: true) }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.prev(autoPlay: true) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let s = song else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: s.name,
            MPMediaItemPropertyArtist: "云弹琴 · CoreMIDI (\(s.keysLabel))",
            MPMediaItemPropertyPlaybackDuration: Double(totalMs) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(currentMs) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
    }
}
