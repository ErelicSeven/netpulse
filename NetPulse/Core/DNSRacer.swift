import Foundation

/// DoH 竞速 + 系统解析基线。
/// 端点全部用 IP 字面量，避免「测解析器之前先解析一次解析器」的循环依赖。
enum DNSRacer {

    private struct DoHJSON: Decodable {
        struct Answer: Decodable {
            let name: String
            let type: Int
            let TTL: Int?
            let data: String
        }
        let Status: Int
        let Answer: [Answer]?
    }

    static func resolve(
        _ resolver: DoHResolver,
        name: String,
        type: String = "A",
        timeout: TimeInterval = 4.0
    ) async -> DoHResult {
        guard var comps = URLComponents(string: resolver.jsonURL) else {
            return DoHResult(resolver: resolver, ms: nil, answers: [], error: "端点无效")
        }
        comps.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "type", value: type)
        ]
        guard let url = comps.url else {
            return DoHResult(resolver: resolver, ms: nil, answers: [], error: "URL 无效")
        }

        var req = URLRequest(url: url)
        req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.waitsForConnectivity = false
        let session = URLSession(configuration: cfg)

        let start = DispatchTime.now().uptimeNanoseconds
        do {
            let (data, resp) = try await session.data(for: req)
            let ns = DispatchTime.now().uptimeNanoseconds &- start
            let ms = Double(ns) / 1_000_000

            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return DoHResult(resolver: resolver, ms: ms, answers: [],
                                 error: "HTTP \(http.statusCode)")
            }
            let json = try JSONDecoder().decode(DoHJSON.self, from: data)
            guard json.Status == 0 else {
                return DoHResult(resolver: resolver, ms: ms, answers: [],
                                 error: "DNS 状态码 \(json.Status)")
            }
            let answers = (json.Answer ?? []).map {
                DoHAnswer(name: $0.name, type: $0.type, ttl: $0.TTL ?? 0, data: $0.data)
            }
            return DoHResult(resolver: resolver, ms: ms, answers: answers,
                             error: answers.isEmpty ? "无记录" : nil)
        } catch {
            return DoHResult(resolver: resolver, ms: nil, answers: [],
                             error: error.localizedDescription)
        }
    }

    /// 全部解析器并发竞速，按耗时升序返回
    static func race(
        name: String,
        resolvers: [DoHResolver] = DoHResolver.presets
    ) async -> [DoHResult] {
        await withTaskGroup(of: DoHResult.self) { group in
            for r in resolvers {
                group.addTask { await resolve(r, name: name) }
            }
            var out: [DoHResult] = []
            for await r in group { out.append(r) }
            return out.sorted { ($0.ms ?? .greatestFiniteMagnitude) < ($1.ms ?? .greatestFiniteMagnitude) }
        }
    }

    /// 系统解析器基线（getaddrinfo），用来判断 DoH 是否真的更快
    static func systemResolve(_ host: String) async -> (ms: Double, ips: [String]) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let start = DispatchTime.now().uptimeNanoseconds
                var hints = addrinfo()
                hints.ai_family = AF_UNSPEC
                // 不设 ai_socktype：不同 SDK 下 SOCK_STREAM 的导入类型不一致，
                // 留空会按 socktype 重复返回，末尾用 Set 去重即可
                var head: UnsafeMutablePointer<addrinfo>?

                var ips: [String] = []
                if getaddrinfo(host, nil, &hints, &head) == 0, let head {
                    var p: UnsafeMutablePointer<addrinfo>? = head
                    while let cur = p {
                        let ai = cur.pointee
                        if ai.ai_family == AF_INET, let sa = ai.ai_addr {
                            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                            var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                                $0.pointee.sin_addr
                            }
                            if inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                                ips.append(String(cString: buf))
                            }
                        } else if ai.ai_family == AF_INET6, let sa = ai.ai_addr {
                            var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                            var addr = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                                $0.pointee.sin6_addr
                            }
                            if inet_ntop(AF_INET6, &addr, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil {
                                ips.append(String(cString: buf))
                            }
                        }
                        p = ai.ai_next
                    }
                    freeaddrinfo(head)
                }
                let ns = DispatchTime.now().uptimeNanoseconds &- start
                cont.resume(returning: (Double(ns) / 1_000_000, Array(Set(ips))))
            }
        }
    }
}
