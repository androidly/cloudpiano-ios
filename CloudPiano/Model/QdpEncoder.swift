import Foundation

/// 明文曲谱 JSON -> QDP1 二进制编码器（与 Android 版 Encode.kt 规则 100% 一致）
enum QdpEncoder {
    struct Encoded {
        let data: Data
        let keys: Int
        let events: Int
        let notes: Int
        let durMs: Int
        let t: Int64
    }

    static func encodeJson(_ jsonData: Data) -> Encoded? {
        guard let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        guard let keys = (obj["键数"] as? NSNumber)?.intValue, (1...88).contains(keys) else {
            return nil
        }
        guard let arr = obj["乐谱"] as? [Any] else {
            return nil
        }
        let t = (obj["时间"] as? NSNumber)?.int64Value ?? 0

        var chords: [[Int]] = []
        var gaps: [Int] = []
        var buf = ""

        func flushChord() {
            guard !buf.isEmpty else { return }
            var notes: [Int] = []
            for seg in buf.split(separator: "|") {
                let s = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !s.isEmpty else { continue }
                var digits = ""
                var started = false
                for ch in s {
                    if ch.isNumber {
                        started = true
                        digits.append(ch)
                    } else if started {
                        break
                    }
                }
                if let p = Int(digits), (0...87).contains(p), !notes.contains(p) {
                    notes.append(p)
                }
            }
            buf.removeAll(keepingCapacity: true)
            guard !notes.isEmpty else { return }
            notes.sort()
            chords.append(notes)
            gaps.append(0)
        }

        for v in arr {
            if let num = v as? NSNumber, !(v is Bool) {
                let gap = num.intValue
                if !buf.isEmpty {
                    flushChord()
                    gaps[gaps.count - 1] = min(max(gap, 0), 600_000)
                } else if !gaps.isEmpty {
                    gaps[gaps.count - 1] = min(max(gaps[gaps.count - 1] + gap, 0), 600_000)
                }
            } else if let str = v as? String {
                buf.append(str)
            }
        }
        flushChord()
        guard !chords.isEmpty else { return nil }

        var out = Data(capacity: 16 + chords.count * 8)
        out.append(contentsOf: [0x51, 0x44, 0x50, 0x31]) // "QDP1"
        out.append(UInt8(keys & 0xFF))
        let n = UInt32(chords.count)
        out.append(UInt8(n & 0xFF))
        out.append(UInt8((n >> 8) & 0xFF))
        out.append(UInt8((n >> 16) & 0xFF))
        out.append(UInt8((n >> 24) & 0xFF))

        var total = 0
        var totalNotes = 0
        for i in 0..<chords.count {
            let ps = chords[i]
            out.append(UInt8(ps.count & 0xFF))
            for p in ps {
                out.append(UInt8(p & 0xFF))
            }
            totalNotes += ps.count
            var g = UInt32(max(0, gaps[i]))
            total += Int(g)
            while true {
                let b = UInt8(g & 0x7F)
                g >>= 7
                if g != 0 {
                    out.append(b | 0x80)
                } else {
                    out.append(b)
                    break
                }
            }
        }
        return Encoded(data: out, keys: keys, events: chords.count, notes: totalNotes, durMs: total, t: t)
    }
}
