import Foundation
import CoreLocation
import Observation

/// 蜂窝信号实地测绘。
///
/// 这是本工具对「流量信号差」最实际的回答：
/// 同一个房间里，位置差一两米，蜂窝信号可能差一个档。
///
/// 两种打点方式：
/// 1. **实测**：位置 + 蜂窝专线上连测若干次，得时延/抖动/丢包
/// 2. **录入**：从系统「工程模式」读出 RSRP / RSRQ / SINR 手动填入
///
/// 为什么要有第二种：iOS 没有公开的信号强度 API，App 读不到 dBm。
/// 但系统自带的工程模式（拨号 *3001#12345#*）能读，App 负责把它记下来并排序。
/// 录入了 RSRP 的点位质量分以 RSRP 为主，那才是真实的空口信号。
@Observable
@MainActor
final class SignalMapper {

    struct Spot: Identifiable, Sendable, Equatable {
        let id = UUID()
        let at: Date
        let lat: Double
        let lon: Double
        let accuracy: Double
        let rat: String
        let label: String

        /// 运营商（由 PLMN 解析，如「中国电信」）
        var carrier: String = "—"
        /// 工程模式里的 PLMN 原文，如 "460 11"
        var plmn: String = ""
        /// 工程模式里的频段号，1 / 3 / 5 / 8 / 28 / 41 / 78 …
        var band: Int?

        // 实测项（录入模式下全为 nil）
        var avgMs: Double?
        var jitterMs: Double?
        var lossRate: Double?

        // 工程模式读数（实测模式下全为 nil）
        var rsrp: Double?
        var rsrq: Double?
        var sinr: Double?

        /// 是否以真实空口信号为准
        var hasRadio: Bool { rsrp != nil }

        var bandInfo: CellularInfo.BandInfo? {
            band.flatMap { CellularInfo.band($0) }
        }

        /// 质量分：越低越好。
        /// 有 RSRP 时以空口信号为主；否则退化为时延综合分。
        var score: Double {
            if let r = rsrp {
                var s = max(0, (-r - 80) * 4)                  // -80dBm 归零，-140dBm → 240
                if let q = rsrq { s += max(0, (-q - 3) * 4) }   // RSRQ -3 归零
                if let n = sinr { s += max(0, (20 - n) * 2) }   // SINR 20dB 归零
                return s
            }
            let a = avgMs ?? 9999
            return a + (jitterMs ?? 0) * 2 + (lossRate ?? 0) * 1000
        }

        var grade: String {
            if let r = rsrp {
                if r >= -95 { return "优" }
                if r >= -105 { return "良" }
                if r >= -115 { return "差" }
                return "极差"
            }
            if score < 80 { return "优" }
            if score < 160 { return "良" }
            if score < 300 { return "差" }
            return "极差"
        }

        var coordText: String {
            String(format: "%.5f, %.5f", lat, lon)
        }

        /// 一行摘要
        var summary: String {
            if let r = rsrp {
                var parts = ["RSRP \(Int(r))dBm"]
                if let q = rsrq { parts.append("RSRQ \(Int(q))dB") }
                if let n = sinr { parts.append("SINR \(Int(n))dB") }
                return parts.joined(separator: " · ")
            }
            if let a = avgMs {
                return "\(Int(a))ms · 抖动 \(Int(jitterMs ?? 0)) · 丢包 \(Int((lossRate ?? 0) * 100))%"
            }
            return "无数据"
        }

        /// 运营商 + 频段描述
        var radioLine: String {
            var s = carrier
            if let b = band {
                s += " · \(CellularInfo.bandText(b))"
                if let bi = bandInfo {
                    s += "（穿透\(CellularInfo.penetrationText(bi.penetration))）"
                }
            }
            return s
        }
    }

    private(set) var spots: [Spot] = []
    private(set) var isRecording = false
    private(set) var progress = ""
    private(set) var lastError: String?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private let lm = CLLocationManager()
    private let delegate = MapperLocationDelegate()
    private let probeTarget = ProbeTarget(
        id: "mapper", name: "测绘探针", host: "223.5.5.5", port: 443,
        region: "国内", tag: .resolver
    )

    init() {
        delegate.onChange = { [weak self] s in
            Task { @MainActor in self?.authorization = s }
        }
        lm.delegate = delegate
        lm.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        authorization = lm.authorizationStatus
    }

    var canRecord: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    func requestPermission() {
        lm.requestWhenInUseAuthorization()
    }

    // MARK: - 方式一：实测

    func recordMeasured(rat: String, label: String, rounds: Int = 5, kind: ProbeKind = .tcp) async {
        guard !isRecording else { return }
        isRecording = true
        lastError = nil
        defer { isRecording = false }

        guard canRecord else {
            lastError = "需要位置权限才能给信号点打位置标签"
            progress = ""
            return
        }

        progress = "定位中…"
        guard let loc = await currentLocation() else {
            lastError = "定位失败，换个开阔位置再试"
            progress = ""
            return
        }
        guard loc.horizontalAccuracy > 0, loc.horizontalAccuracy < 60 else {
            lastError = "定位精度 \(Int(loc.horizontalAccuracy))m 不足，等 GPS 稳定再打点"
            progress = ""
            return
        }

        var samples: [Double] = []
        var failures = 0
        for i in 1...rounds {
            progress = "蜂窝探测中 \(i)/\(rounds)…"
            let s = await LatencyProbe.measure(
                host: probeTarget.host, port: probeTarget.port,
                kind: kind, scope: .cellular, timeout: 3
            )
            switch s.outcome {
            case .success(let ms): samples.append(ms)
            case .failure, .timeout: failures += 1
            }
        }

        guard !samples.isEmpty else {
            lastError = "该位置蜂窝完全不可达（\(failures)/\(rounds) 次失败）。可改用「录入读数」方式打点。"
            progress = ""
            return
        }

        let avg = samples.reduce(0, +) / Double(samples.count)
        var j = 0.0
        if samples.count > 1 {
            for i in 1..<samples.count { j += abs(samples[i] - samples[i - 1]) }
            j /= Double(samples.count - 1)
        }

        spots.append(Spot(
            at: Date(), lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
            accuracy: loc.horizontalAccuracy, rat: rat,
            label: label.isEmpty ? "点 \(spots.count + 1)" : label,
            avgMs: avg, jitterMs: j, lossRate: Double(failures) / Double(rounds)
        ))
        spots.sort { $0.score < $1.score }
        progress = ""
    }

    // MARK: - 方式二：录入工程模式读数

    func recordManual(
        rat: String, label: String,
        plmn: String, band: Int?,
        rsrp: Double?, rsrq: Double?, sinr: Double?
    ) async {
        guard !isRecording else { return }
        isRecording = true
        lastError = nil
        defer { isRecording = false }

        guard rsrp != nil || rsrq != nil || sinr != nil else {
            lastError = "至少填一项读数"
            return
        }
        guard canRecord else {
            lastError = "需要位置权限才能给信号点打位置标签"
            return
        }

        progress = "定位中…"
        guard let loc = await currentLocation() else {
            lastError = "定位失败，换个开阔位置再试"
            progress = ""
            return
        }

        var spot = Spot(
            at: Date(), lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
            accuracy: loc.horizontalAccuracy, rat: rat,
            label: label.isEmpty ? "点 \(spots.count + 1)" : label,
            rsrp: rsrp, rsrq: rsrq, sinr: sinr
        )
        spot.plmn = plmn
        spot.band = band
        spot.carrier = CellularInfo.carrier(plmn: plmn)?.name
            ?? (plmn.isEmpty ? "—" : "PLMN \(plmn)")

        spots.append(spot)
        spots.sort { $0.score < $1.score }
        progress = ""
    }

    func clear() { spots.removeAll() }

    var best: Spot? { spots.first }
    var worst: Spot? { spots.last }

    var meanScore: Double? {
        guard !spots.isEmpty else { return nil }
        return spots.map(\.score).reduce(0, +) / Double(spots.count)
    }

    // MARK: - 跨运营商对比

    struct CarrierRow: Identifiable, Sendable {
        var id: String { carrier }
        let carrier: String
        let count: Int
        let bestRsrp: Double?
        let bestBand: Int?
        let bestScore: Double
    }

    /// 按运营商分组，每组取最好的一个点。
    /// 「同屋另一台手机信号好」通常是换了运营商，这里把差距量化出来。
    var carrierRows: [CarrierRow] {
        var groups: [String: [Spot]] = [:]
        for s in spots where s.hasRadio {
            groups[s.carrier, default: []].append(s)
        }
        return groups.map { key, list in
            let best = list.min { $0.score < $1.score }!
            return CarrierRow(
                carrier: key,
                count: list.count,
                bestRsrp: best.rsrp,
                bestBand: best.band,
                bestScore: best.score
            )
        }
        .sorted { $0.bestScore < $1.bestScore }
    }

    /// 是否存在明显的运营商差距（值得换卡）
    var carrierGap: (better: CarrierRow, worse: CarrierRow)? {
        let rows = carrierRows
        guard rows.count >= 2,
              let a = rows.first, let b = rows.last,
              let ra = a.bestRsrp, let rb = b.bestRsrp,
              rb - ra >= 8
        else { return nil }
        return (a, b)
    }

    private func currentLocation() async -> CLLocation? {
        await withCheckedContinuation { cont in
            let holder = LocationContinuation(cont)
            delegate.onLocation = { loc in holder.resume(loc) }
            lm.requestLocation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { holder.resume(nil) }
        }
    }
}

private final class LocationContinuation: @unchecked Sendable {
    private var cont: CheckedContinuation<CLLocation?, Never>?
    private let lock = NSLock()

    init(_ c: CheckedContinuation<CLLocation?, Never>) { cont = c }

    func resume(_ v: CLLocation?) {
        lock.lock()
        let c = cont
        cont = nil
        lock.unlock()
        c?.resume(returning: v)
    }
}

private final class MapperLocationDelegate: NSObject, CLLocationManagerDelegate {
    var onChange: ((CLAuthorizationStatus) -> Void)?
    var onLocation: ((CLLocation?) -> Void)?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onChange?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        onLocation?(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onLocation?(nil)
    }
}
