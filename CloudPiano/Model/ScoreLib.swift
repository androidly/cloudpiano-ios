import Foundation
import zlib

/// 播放用事件序列（由 C 层 cp_parse_qdp1 零分配生成）
final class ScoreEvents {
    let keys: Int
    let count: Int
    let tUs: [Int64]
    let holdUs: [Int64]
    let packs: [UInt64]
    let notes: Int
    let totalMs: Int

    init(keys: Int, count: Int, tUs: [Int64], holdUs: [Int64], packs: [UInt64], notes: Int, totalMs: Int) {
        self.keys = keys
        self.count = count
        self.tUs = tUs
        self.holdUs = holdUs
        self.packs = packs
        self.notes = notes
        self.totalMs = totalMs
    }
}

/// 增量曲谱本地索引条目
struct ExtraSongRecord: Codable {
    let name: String
    let file: String
    let keys: Int
    let events: Int
    let durMs: Int
    let t: Int64
    let empty: Bool
}

/// 曲库管理：支持 Bundle 内置 index.bin + scores.qdz（mmap 直读 + zlib 按需解压），以及 Documents/extra 增量曲库。
final class ScoreLib {
    static let shared = ScoreLib()
    private let lock = NSLock()
    private var qdzData: Data?

    var extraDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("extra", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var extraIndexURL: URL {
        extraDir.appendingPathComponent("_index.json")
    }

    func loadExtraRecords() -> [String: ExtraSongRecord] {
        guard let data = try? Data(contentsOf: extraIndexURL),
              let map = try? JSONDecoder().decode([String: ExtraSongRecord].self, from: data) else {
            return [:]
        }
        return map
    }

    func saveExtraRecords(_ map: [String: ExtraSongRecord]) {
        if let data = try? JSONEncoder().encode(map) {
            try? data.write(to: extraIndexURL, options: .atomic)
        }
    }

    func clearExtra() {
        try? FileManager.default.removeItem(at: extraDir)
    }

    func extraCount() -> Int {
        loadExtraRecords().values.filter { !$0.empty }.count
    }

    /// 查找 index.bin / scores.qdz：优先 Documents（允许用户通过文件 App 拖入），其次主 Bundle
    private func locateResource(_ filename: String) -> URL? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let userFile = docs.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: userFile.path) {
            return userFile
        }
        let name = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Resources") {
            return url
        }
        return Bundle.main.url(forResource: name, withExtension: ext)
    }

    /// 读取内置 QIDX 二进制索引 + 增量曲库索引
    func loadIndex() -> [Song] {
        var out: [Song] = []
        out.reserveCapacity(9000)

        if let idxURL = locateResource("index.bin"),
           let data = try? Data(contentsOf: idxURL, options: .mappedIfSafe) {
            parseQidx(data, into: &out)
        }

        let extras = loadExtraRecords()
        var existing = Set(out.map { $0.name })
        for rec in extras.values where !rec.empty {
            if existing.contains(rec.name) {
                out.removeAll { $0.name == rec.name }
            }
            existing.insert(rec.name)
            out.append(Song(
                id: "x:\(rec.name)",
                name: rec.name,
                keys: rec.keys,
                events: rec.events,
                durMs: rec.durMs,
                t: rec.t,
                off: 0,
                len: 0,
                zOff: 0,
                zLen: 0,
                file: rec.file,
                src: 1
            ))
        }

        out.sort { $0.t > $1.t }
        return out
    }

    private func parseQidx(_ data: Data, into out: inout [Song]) {
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            let total = data.count
            var p = 0

            func u8() -> Int? {
                guard p < total else { return nil }
                defer { p += 1 }
                return Int(base[p])
            }
            func u16() -> Int? {
                guard p + 2 <= total else { return nil }
                defer { p += 2 }
                return Int(base[p]) | (Int(base[p + 1]) << 8)
            }
            func u32() -> UInt32? {
                guard p + 4 <= total else { return nil }
                defer { p += 4 }
                return UInt32(base[p]) |
                       (UInt32(base[p + 1]) << 8) |
                       (UInt32(base[p + 2]) << 16) |
                       (UInt32(base[p + 3]) << 24)
            }
            func i64() -> Int64? {
                guard p + 8 <= total else { return nil }
                defer { p += 8 }
                var v: UInt64 = 0
                for i in 0..<8 {
                    v |= UInt64(base[p + i]) << (8 * i)
                }
                return Int64(bitPattern: v)
            }

            guard let m0 = u8(), let m1 = u8(), let m2 = u8(), let m3 = u8(),
                  m0 == 0x51, m1 == 0x49, m2 == 0x44, m3 == 0x58,
                  let ver = u16(), ver == 1,
                  let count = u32(), count > 0 else {
                return
            }

            for i in 0..<Int(count) {
                guard let nl = u16(), p + nl <= total else { break }
                let nameData = Data(bytes: base + p, count: nl)
                p += nl
                let name = String(data: nameData, encoding: .utf8) ?? ""
                guard let keys = u8(),
                      let events = u32(),
                      let dur = u32(),
                      let t = i64(),
                      let zo = u32(),
                      let zl = u32(),
                      let rawLen = u32() else { break }

                out.append(Song(
                    id: String(i),
                    name: name,
                    keys: keys,
                    events: Int(events),
                    durMs: Int(dur),
                    t: t,
                    off: 0,
                    len: Int(rawLen),
                    zOff: Int64(zo),
                    zLen: Int(zl),
                    file: "",
                    src: 0
                ))
            }
        }
    }

    private func loadQdz() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let d = qdzData { return d }
        guard let url = locateResource("scores.qdz"),
              let d = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        qdzData = d
        return d
    }

    /// 标准 zlib 解压（兼容 Android java.util.zip.Inflater，含 2 字节 zlib 头）
    private func zlibInflate(_ src: Data, off: Int, len: Int, expectedRawLen: Int) -> Data? {
        guard off >= 0, len > 0, off + len <= src.count else { return nil }
        let outCap = max(expectedRawLen, len * 4, 256)
        var out = Data(count: outCap)
        var actualOut: Int = 0

        let ok: Bool = src.withUnsafeBytes { srcRaw in
            guard let srcBase = srcRaw.bindMemory(to: Bytef.self).baseAddress else { return false }
            return out.withUnsafeMutableBytes { dstRaw in
                guard let dstBase = dstRaw.bindMemory(to: Bytef.self).baseAddress else { return false }
                var stream = z_stream()
                stream.next_in = UnsafeMutablePointer(mutating: srcBase.advanced(by: off))
                stream.avail_in = uInt(len)
                stream.next_out = dstBase
                stream.avail_out = uInt(outCap)

                guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                    return false
                }
                defer { inflateEnd(&stream) }
                let rc = inflate(&stream, Z_FINISH)
                actualOut = Int(stream.total_out)
                return rc == Z_STREAM_END || actualOut > 0
            }
        }
        guard ok, actualOut > 0 else { return nil }
        out.count = actualOut
        return out
    }

    /// 解析一首曲谱为播放批次（通过 C 层 cp_parse_qdp1 极速解析）
    func events(for song: Song, speed: Float, transpose: Bool, multiFinger: Bool) -> (ScoreEvents?, String?) {
        let rawBytes: Data
        if song.src == 1 || !song.file.isEmpty {
            let url = extraDir.appendingPathComponent(song.file)
            guard let d = try? Data(contentsOf: url) else {
                return (nil, "增量曲谱文件缺失：\(song.file)")
            }
            rawBytes = d
        } else {
            guard let whole = loadQdz() else {
                return (nil, "未找到内置曲谱包 scores.qdz")
            }
            if song.zLen > 0 {
                guard let dec = zlibInflate(whole, off: Int(song.zOff), len: song.zLen, expectedRawLen: song.len) else {
                    return (nil, "曲谱 zlib 解压失败")
                }
                rawBytes = dec
            } else {
                let start = Int(song.off)
                let end = min(whole.count, start + max(song.len, 9))
                guard start >= 0, end > start else {
                    return (nil, "曲谱偏移越界")
                }
                rawBytes = whole.subdata(in: start..<end)
            }
        }

        let parsed: ScoreEvents? = rawBytes.withUnsafeBytes { ptr in
            guard let base = ptr.bindMemory(to: UInt8.self).baseAddress else { return nil }
            guard let evPtr = cp_parse_qdp1(base, rawBytes.count, speed, transpose ? 1 : 0, multiFinger ? 1 : 0) else {
                return nil
            }
            defer { cp_score_free(evPtr) }
            let cnt = Int(evPtr.pointee.count)
            guard cnt > 0 else { return nil }
            let tArr = Array(UnsafeBufferPointer(start: evPtr.pointee.t_us, count: cnt))
            let hArr = Array(UnsafeBufferPointer(start: evPtr.pointee.hold_us, count: cnt))
            let pArr = Array(UnsafeBufferPointer(start: evPtr.pointee.packs, count: cnt))
            return ScoreEvents(
                keys: Int(evPtr.pointee.keys),
                count: cnt,
                tUs: tArr,
                holdUs: hArr,
                packs: pArr,
                notes: Int(evPtr.pointee.notes),
                totalMs: Int(evPtr.pointee.total_ms)
            )
        }

        if let ev = parsed {
            return (ev, nil)
        }
        return (nil, "曲谱解析失败：\(song.name)")
    }
}
