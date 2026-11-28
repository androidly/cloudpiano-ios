import Foundation

/// 曲库增量更新器（与 Android Updater.kt 完全一致的 OSS 清单解析与本地 QDP1 落盘）
@MainActor
final class LibraryUpdater: ObservableObject {
    static let shared = LibraryUpdater()

    @Published var running = false
    @Published var message = ""
    @Published var progress: Double = 0
    @Published var total = 0
    @Published var done = 0
    @Published var added = 0

    private init() {}

    func safeName(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        var out = ""
        for scalar in s.unicodeScalars {
            out.append(allowed.contains(scalar) ? Character(scalar) : "_")
        }
        let base = String(out.prefix(48))
        var h: UInt32 = 2166136261
        for b in s.utf8 {
            h ^= UInt32(b)
            h = h &* 16777619
        }
        return "\(base)_\(String(h, radix: 16))"
    }

    func runUpdate(currentSongs: [Song], force: Bool = false) async -> [Song]? {
        guard !running else { return nil }
        guard OssClient.isEnabled else {
            message = "未配置更新源"
            return nil
        }

        running = true
        message = "检查曲库更新…"
        progress = 0
        total = 0
        done = 0
        added = 0

        defer { running = false }

        guard let manifestData = try? await OssClient.fetch(key: OssClient.manifestKey),
              let manifestText = String(data: manifestData, encoding: .utf8) else {
            message = "更新服务器不可达"
            return nil
        }

        guard let (verLong, list) = parseManifest(manifestText) else {
            message = "清单格式异常"
            return nil
        }

        let ver = String(verLong)
        let cfg = AppConfig.shared
        if verLong != 0 && ver == cfg.libVersion && !force && !currentSongs.isEmpty {
            message = "已是最新（v\(ver)）"
            return nil
        }

        var have: [String: Int64] = [:]
        have.reserveCapacity(currentSongs.count)
        for s in currentSongs { have[s.name] = s.t }

        let todo = list.filter { item in
            guard let old = have[item.0] else { return true }
            return old != item.1
        }

        total = todo.count
        if todo.isEmpty {
            cfg.libVersion = ver
            message = "已是最新 · \(list.count) 首"
            return nil
        }

        var records = ScoreLib.shared.loadExtraRecords()
        var fail = 0
        let extraDir = ScoreLib.shared.extraDir

        for (idx, item) in todo.enumerated() {
            let (name, ts) = item
            message = "下载：\(name)"
            do {
                let body = try await OssClient.fetch(key: OssClient.songsDir + name)
                if let enc = QdpEncoder.encodeJson(body) {
                    let fn = safeName(name) + ".qdp"
                    let dst = extraDir.appendingPathComponent(fn)
                    try enc.data.write(to: dst, options: .atomic)
                    records[name] = ExtraSongRecord(
                        name: name, file: fn, keys: enc.keys,
                        events: enc.events, durMs: enc.durMs, t: ts, empty: false
                    )
                    added += 1
                } else {
                    records[name] = ExtraSongRecord(
                        name: name, file: "", keys: 88,
                        events: 0, durMs: 0, t: ts, empty: true
                    )
                }
            } catch {
                fail += 1
            }
            done = idx + 1
            progress = Double(done) / Double(max(1, total))
        }

        ScoreLib.shared.saveExtraRecords(records)
        cfg.libVersion = ver
        message = "更新完成 · 新增 \(added) 首" + (fail > 0 ? "（\(fail) 首失败）" : "")
        return await Task.detached(priority: .userInitiated) {
            ScoreLib.shared.loadIndex()
        }.value
    }

    private func parseManifest(_ text: String) -> (Int64, [(String, Int64)])? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let ver = (obj["时间"] as? NSNumber)?.int64Value ?? 0
        let arr = (obj["歌单"] as? [[String: Any]]) ?? (obj["songs"] as? [[String: Any]]) ?? []
        var list: [(String, Int64)] = []
        list.reserveCapacity(arr.count)
        for e in arr {
            let name = (e["歌名"] as? String) ?? (e["n"] as? String) ?? ""
            guard !name.isEmpty else { continue }
            let ts = (e["时间"] as? NSNumber)?.int64Value ?? (e["t"] as? NSNumber)?.int64Value ?? 0
            list.append((name, ts))
        }
        return (ver, list)
    }
}
