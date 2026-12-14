import Foundation
import Network

// MARK: - 探测类型

enum ProbeKind: String, CaseIterable, Sendable, Identifiable {
    case tcp, tls, quic
    var id: String { rawValue }

    var label: String {
        switch self {
        case .tcp:  return "TCP"
        case .tls:  return "TLS"
        case .quic: return "QUIC"
        }
    }

    var note: String {
        switch self {
        case .tcp:  return "三次握手，测纯链路 RTT"
        case .tls:  return "含握手，贴近真实业务"
        case .quic: return "HTTP/3，弱网下建连更快"
        }
    }
}

/// 探测走哪条物理链路。
/// 「仅蜂窝」是本工具评估流量信号的核心手段——把 Wi-Fi 排除在外，测出来的才是流量链路本身。
enum ScanScope: String, CaseIterable, Sendable, Identifiable {
    case any, cellular, wifi
    var id: String { rawValue }

    var label: String {
        switch self {
        case .any:      return "自动"
        case .cellular: return "仅蜂窝"
        case .wifi:     return "仅 Wi-Fi"
        }
    }

    var note: String {
        switch self {
        case .any:      return "走系统默认路由，通常是 Wi-Fi 优先"
        case .cellular: return "强制走蜂窝流量，反映真实信号质量"
        case .wifi:     return "强制走 Wi-Fi，用于与蜂窝对比"
        }
    }

    var interfaceType: NWInterface.InterfaceType? {
        switch self {
        case .any:      return nil
        case .cellular: return .cellular
        case .wifi:     return .wifi
        }
    }
}

enum ProbeOutcome: Sendable, Equatable {
    case success(ms: Double)
    case failure(String)
    case timeout

    var ms: Double? {
        switch self {
        case .success(let m): return m
        default: return nil
        }
    }

    var errorText: String? {
        switch self {
        case .success: return nil
        case .failure(let e): return e
        case .timeout: return "超时"
        }
    }
}

// MARK: - 探测目标

struct ProbeTarget: Identifiable, Hashable, Sendable {
    enum Tag: String, Sendable {
        case resolver = "解析"
        case site = "站点"
    }

    let id: String
    let name: String
    let host: String
    let port: UInt16
    let region: String
    let tag: Tag

    static let presets: [ProbeTarget] = [
        .init(id: "ali-dns",   name: "阿里 DNS",   host: "223.5.5.5",        port: 443, region: "国内", tag: .resolver),
        .init(id: "dnspod",    name: "DNSPod",     host: "1.12.12.12",       port: 443, region: "国内", tag: .resolver),
        .init(id: "baidu-dns", name: "百度 DNS",   host: "180.76.76.76",     port: 443, region: "国内", tag: .resolver),
        .init(id: "114-dns",   name: "114 DNS",    host: "114.114.114.114",  port: 443, region: "国内", tag: .resolver),
        .init(id: "cf",        name: "Cloudflare", host: "1.1.1.1",          port: 443, region: "海外", tag: .resolver),
        .init(id: "quad9",     name: "Quad9",      host: "9.9.9.9",          port: 443, region: "海外", tag: .resolver),
        .init(id: "google",    name: "Google DNS", host: "8.8.8.8",          port: 443, region: "海外", tag: .resolver),
        .init(id: "bili",      name: "哔哩哔哩",   host: "www.bilibili.com", port: 443, region: "国内", tag: .site),
        .init(id: "taobao",    name: "淘宝",       host: "www.taobao.com",   port: 443, region: "国内", tag: .site),
        .init(id: "baidu",     name: "百度",       host: "www.baidu.com",    port: 443, region: "国内", tag: .site),
        .init(id: "apple-cn",  name: "Apple 中国", host: "www.apple.com.cn", port: 443, region: "国内", tag: .site),
        .init(id: "github",    name: "GitHub",     host: "github.com",       port: 443, region: "海外", tag: .site)
    ]
}

// MARK: - 聚合统计

struct NodeStat: Identifiable, Sendable {
    let target: ProbeTarget
    var samples: [Double]
    var failures: Int
    var timeouts: Int
    var cellularHits: Int
    var wifiHits: Int

    var id: String { target.id }

    init(target: ProbeTarget,
         samples: [Double] = [],
         failures: Int = 0,
         timeouts: Int = 0,
         cellularHits: Int = 0,
         wifiHits: Int = 0) {
        self.target = target
        self.samples = samples
        self.failures = failures
        self.timeouts = timeouts
        self.cellularHits = cellularHits
        self.wifiHits = wifiHits
    }

    var attempts: Int { samples.count + failures + timeouts }

    var lossRate: Double {
        attempts == 0 ? 0 : Double(failures + timeouts) / Double(attempts)
    }

    var min: Double? { samples.min() }

    var avg: Double? {
        samples.isEmpty ? nil : samples.reduce(0, +) / Double(samples.count)
    }

    /// 相邻样本平均绝对差，反映链路抖动
    var jitter: Double? {
        guard samples.count > 1 else { return nil }
        var d = 0.0
        for i in 1..<samples.count { d += abs(samples[i] - samples[i - 1]) }
        return d / Double(samples.count - 1)
    }

    /// 实际走了哪条链路。用来校验「仅蜂窝」是否真的生效
    var onCellular: Bool { cellularHits > wifiHits }

    /// 综合评分：越低越好。延迟为主，抖动双倍惩罚，丢包按 1% = 10ms 折算
    var score: Double {
        guard let a = avg else { return .greatestFiniteMagnitude }
        return a + (jitter ?? 0) * 2 + lossRate * 1000
    }

    mutating func record(_ s: ProbeSample) {
        switch s.outcome {
        case .success(let ms):
            samples.append(ms)
            if s.isCellular { cellularHits += 1 }
            if s.isWiFi { wifiHits += 1 }
        case .failure:
            failures += 1
        case .timeout:
            timeouts += 1
        }
    }
}

// MARK: - DNS 竞速

struct DoHResolver: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let jsonURL: String   // JSON 查询端点（用于测速）
    let dohURL: String    // 下发给系统的 DoH 配置地址
    let bootstrapIP: String

    static let presets: [DoHResolver] = [
        .init(id: "ali",   name: "阿里 DoH",    jsonURL: "https://223.5.5.5/resolve",
              dohURL: "https://223.5.5.5/dns-query", bootstrapIP: "223.5.5.5"),
        .init(id: "pod",   name: "DNSPod DoH",  jsonURL: "https://1.12.12.12/dns-query",
              dohURL: "https://1.12.12.12/dns-query", bootstrapIP: "1.12.12.12"),
        .init(id: "cf",    name: "Cloudflare",  jsonURL: "https://1.1.1.1/dns-query",
              dohURL: "https://1.1.1.1/dns-query", bootstrapIP: "1.1.1.1"),
        .init(id: "quad9", name: "Quad9",       jsonURL: "https://9.9.9.9:5053/dns-query",
              dohURL: "https://9.9.9.9:5053/dns-query", bootstrapIP: "9.9.9.9"),
        .init(id: "gg",    name: "Google DoH",  jsonURL: "https://8.8.8.8/resolve",
              dohURL: "https://8.8.8.8/dns-query", bootstrapIP: "8.8.8.8")
    ]
}

struct DoHAnswer: Sendable, Hashable {
    let name: String
    let type: Int
    let ttl: Int
    let data: String
}

struct DoHResult: Identifiable, Sendable {
    var id: String { resolver.id }
    let resolver: DoHResolver
    let ms: Double?
    let answers: [DoHAnswer]
    let error: String?

    var ok: Bool { ms != nil && !answers.isEmpty }
}

// MARK: - 建议

struct Recommendation: Identifiable, Sendable {
    enum Level: String, Sendable {
        case critical, warn, good, info
    }

    let id = UUID()
    let level: Level
    let title: String
    let detail: String
    /// 建议去「设置」里改的具体项；nil 表示只是提示
    let settingsPath: String?
    /// 是否属于「一键下发」动作（目前只有 DoH）
    let isDoHAction: Bool

    init(level: Level, title: String, detail: String,
         settingsPath: String? = nil, isDoHAction: Bool = false) {
        self.level = level
        self.title = title
        self.detail = detail
        self.settingsPath = settingsPath
        self.isDoHAction = isDoHAction
    }
}
