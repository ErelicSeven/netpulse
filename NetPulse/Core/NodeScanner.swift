import Foundation
import Observation

/// 并发链路扫描：把所有目标排队探测，实时回填统计。
/// scope 决定走哪条物理链路——「仅蜂窝」是评估流量信号质量的核心手段。
@Observable
@MainActor
final class NodeScanner {

    private(set) var stats: [NodeStat] = []
    private(set) var isRunning = false
    private(set) var progress: Double = 0
    private(set) var lastRun: Date?

    private(set) var kind: ProbeKind = .tls
    private(set) var scope: ScanScope = .cellular

    func setKind(_ k: ProbeKind) {
        guard !isRunning else { return }
        kind = k
    }

    func setScope(_ s: ScanScope) {
        guard !isRunning else { return }
        scope = s
    }

    func scan(
        targets: [ProbeTarget] = ProbeTarget.presets,
        rounds: Int = 3,
        maxParallel: Int = 6
    ) async {
        guard !isRunning else { return }
        isRunning = true
        progress = 0

        var acc: [String: NodeStat] = [:]
        for t in targets { acc[t.id] = NodeStat(target: t) }

        let jobs = targets.flatMap { t in (0..<rounds).map { _ in t } }
        let total = Double(jobs.count)
        var done = 0.0

        let k = kind
        let sc = scope

        await withTaskGroup(of: (String, ProbeSample).self) { group in
            var next = 0
            while next < jobs.count && next < maxParallel {
                let t = jobs[next]
                group.addTask {
                    (t.id, await LatencyProbe.measure(host: t.host, port: t.port, kind: k, scope: sc))
                }
                next += 1
            }

            while let (id, sample) = await group.next() {
                done += 1
                progress = done / total
                if var s = acc[id] {
                    s.record(sample)
                    acc[id] = s
                }
                stats = acc.values.sorted { $0.score < $1.score }

                if next < jobs.count {
                    let t = jobs[next]
                    group.addTask {
                        (t.id, await LatencyProbe.measure(host: t.host, port: t.port, kind: k, scope: sc))
                    }
                    next += 1
                }
            }
        }

        stats = acc.values.sorted { $0.score < $1.score }
        lastRun = Date()
        isRunning = false
    }

    var best: NodeStat? {
        stats.first { $0.avg != nil }
    }

    /// 是否真的按指定链路跑了。用来防止「选了仅蜂窝其实测的是 Wi-Fi」
    var scopeHonored: Bool {
        guard scope != .any, !stats.isEmpty else { return true }
        let cell = stats.reduce(0) { $0 + $1.cellularHits }
        let wifi = stats.reduce(0) { $0 + $1.wifiHits }
        guard cell + wifi > 0 else { return true }
        return scope == .cellular ? cell >= wifi : wifi >= cell
    }

    /// 整体均值：所有可达目标的平均延迟
    var overallAvg: Double? {
        let all = stats.compactMap(\.avg)
        guard !all.isEmpty else { return nil }
        return all.reduce(0, +) / Double(all.count)
    }

    /// 整体丢包率
    var overallLoss: Double {
        let attempts = stats.reduce(0) { $0 + $1.attempts }
        guard attempts > 0 else { return 0 }
        let lost = stats.reduce(0) { $0 + $1.failures + $1.timeouts }
        return Double(lost) / Double(attempts)
    }
}
