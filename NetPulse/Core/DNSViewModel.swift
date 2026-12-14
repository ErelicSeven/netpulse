import Foundation
import Observation

/// DNS 竞速编排：DoH 并发测速 + 系统解析基线对比
@Observable
@MainActor
final class DNSViewModel {

    private(set) var results: [DoHResult] = []
    private(set) var systemMs: Double?
    private(set) var systemIPs: [String] = []
    private(set) var isRunning = false
    private(set) var domain = "www.apple.com.cn"

    func setDomain(_ d: String) {
        let t = d.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        domain = t
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        results = []
        systemMs = nil
        systemIPs = []

        async let raceResults = DNSRacer.race(name: domain)
        async let sys = DNSRacer.systemResolve(domain)

        let (r, s) = await (raceResults, sys)
        results = r
        systemMs = s.ms
        systemIPs = s.ips
        isRunning = false
    }

    var best: DoHResult? {
        results.first { $0.ok }
    }

    /// 最快 DoH 相对系统解析节省的毫秒数；负数说明系统解析更快
    var gainMs: Double? {
        guard let b = best, let bms = b.ms, let sys = systemMs else { return nil }
        return sys - bms
    }
}
