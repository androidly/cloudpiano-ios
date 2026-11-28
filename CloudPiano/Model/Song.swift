import Foundation

/// 曲库条目（兼容 Android 版 index.bin / scores.qdz 与 OSS 增量曲谱）
struct Song: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let keys: Int
    let events: Int
    let durMs: Int
    let t: Int64
    let off: Int64
    let len: Int
    let zOff: Int64
    let zLen: Int
    let file: String
    let src: Int // 0 = 内置包，1 = OSS 增量

    var durationText: String {
        let s = max(0, durMs / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var density: Double {
        guard durMs > 0 else { return 0 }
        return Double(events) * 1000.0 / Double(durMs)
    }

    var keysLabel: String {
        switch keys {
        case 88: return "88 键"
        case 36: return "36 键"
        case 21: return "21 键"
        case 15: return "15 键"
        default: return "\(keys) 键"
        }
    }
}

enum SongCategory: Int, CaseIterable, Identifiable {
    case all = 0
    case acg = 1
    case pop = 2
    case gufeng = 3
    case ost = 4
    case game = 5
    case classical = 6

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .acg: return "动漫"
        case .pop: return "流行"
        case .gufeng: return "古风"
        case .ost: return "影视"
        case .game: return "游戏"
        case .classical: return "纯音"
        }
    }

    func matches(_ song: Song) -> Bool {
        if self == .all { return true }
        let n = song.name.lowercased()
        switch self {
        case .all:
            return true
        case .acg:
            return ["动漫", "二次元", "鬼灭", "进击", "火影", "海贼", "千与千寻", "久石让", "宫崎骏", "你的名字", "天气之子", "铃芽", "初音", "东方", "unravel", "lemon", "radwimps"].contains { n.contains($0) }
        case .pop:
            return ["周杰伦", "林俊杰", "邓紫棋", "薛之谦", "陈奕迅", "毛不易", "晴天", "七里香", "夜曲", "稻香", "孤勇者", "起风了", "告白气球", "流行"].contains { n.contains($0) }
        case .gufeng:
            return ["古风", "青花瓷", "兰亭序", "烟花易冷", "东风破", "红尘客栈", "大鱼", "赤伶", "牵丝戏", "清明上河图", "琵琶", "长安", "江南"].contains { n.contains($0) }
        case .ost:
            return ["电影", "插曲", "主题曲", "片尾曲", "片头曲", "ost", "tv", "剧", "爱乐之城", "泰坦尼克", "权游", "星际穿越"].contains { n.contains($0) }
        case .game:
            return ["原神", "光遇", "崩坏", "明日方舟", "王者", "英雄联盟", "我的世界", "植物大战僵尸", "超级玛丽", "塞尔达", "undertale", "megalovania", "hollow", "sky"].contains { n.contains($0) }
        case .classical:
            return ["肖邦", "贝多芬", "莫扎特", "巴赫", "李斯特", "德彪西", "克莱德曼", "卡农", "梦中的婚礼", "致爱丽丝", "月光", "夜的钢琴曲", "river flows", "kiss the rain", "canon", "sonata", "nocturne"].contains { n.contains($0) }
        }
    }
}

enum SongSortMode: Int, CaseIterable, Identifiable {
    case time = 0
    case name = 1
    case duration = 2
    case keys = 3
    case density = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .time: return "时间"
        case .name: return "名称"
        case .duration: return "时长"
        case .keys: return "键数"
        case .density: return "密度"
        }
    }
}
