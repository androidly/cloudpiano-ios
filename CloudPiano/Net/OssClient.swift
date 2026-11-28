import Foundation

/// 直连 OSS 客户端：所有节点、Bucket 与 HMAC-SHA1 签名均在 C 层 cp_core.c 内完成，Swift 层无任何明文密钥。
enum OssClient {
    static let manifestKey = "mubanBF2/歌单.txt"
    static let songsDir = "AllSongs/"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.connectionProxyDictionary = [:] // 绕过系统代理，与 Android Proxy.NO_PROXY 一致
        return URLSession(configuration: cfg)
    }()

    static var isEnabled: Bool {
        cp_oss_is_enabled() != 0
    }

    private static func gmtNow() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(abbreviation: "GMT")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return fmt.string(from: Date())
    }

    static func fetch(key: String) async throws -> Data {
        let dateStr = gmtNow()
        var urlBuf = [CChar](repeating: 0, count: 2560)
        var authBuf = [CChar](repeating: 0, count: 256)

        let ok = key.withCString { kPtr in
            dateStr.withCString { dPtr in
                cp_oss_sign_request(kPtr, dPtr, &urlBuf, urlBuf.count, &authBuf, authBuf.count)
            }
        }
        guard ok != 0 else {
            throw URLError(.userAuthenticationRequired)
        }

        let urlStr = String(cString: urlBuf)
        let authStr = String(cString: authBuf)
        guard let url = URL(string: urlStr) else {
            throw URLError(.badURL)
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(dateStr, forHTTPHeaderField: "Date")
        req.setValue("CloudPiano-iOS/1.4", forHTTPHeaderField: "User-Agent")
        if !authStr.isEmpty {
            req.setValue(authStr, forHTTPHeaderField: "Authorization")
        }

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
