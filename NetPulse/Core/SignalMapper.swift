import Foundation
import CoreLocation
import Observation

/// 蜂窝信号实地测绘。
///
/// 这是本工具对「流量信号差」最实际的回答：
/// 同一个房间里，位置差一两米，蜂窝信号可能差一个档。
/// 做法是带着手机走一圈，逐点记录「位置 + 制式 + 蜂窝专线延迟」，
/// 最后按质量排序，直接告诉你站哪儿信号最好。
///
/// 记录的是可测指标（制式、延迟、抖动、丢包），不是 dBm——iOS 没有公开的 dBm 接口。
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
        let avgMs: Double
        let jitterMs: Double
        let lossRate: Double
        let label: String

        /// 质量分：越低越好
        var score: Double {
            avgMs + jitterMs * 2 + lossRate * 1000
        }

        var grade: String {
            if score < 80 { return "优" }
            if score < 160 { return "良" }
            if score < 300 { return "差" }
            return "极差"
        }

        var coordText: String {
            String(format: "%.5f, %.5f", lat, lon)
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

    /// 在当前位置打一个点：取定位 → 蜂窝专线上连续探测若干次 → 落库
    func recordSpot(
        rat: String,
        label: String,
        rounds: Int = 5,
        kind: ProbeKind = .tcp
    ) async {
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

        progress = "蜂窝探测中…"
        var samples: [Double] = []
        var failures = 0
        for i in 1...rounds {
            progress = "蜂窝探测中 \(i)/\(rounds)…"
            let s = await LatencyProbe.measure(
                host: probeTarget.host,
                port: probeTarget.port,
                kind: kind,
                scope: .cellular,
                timeout: 3
            )
            switch s.outcome {
            case .success(let ms): samples.append(ms)
            case .failure, .timeout: failures += 1
            }
        }

        guard !samples.isEmpty else {
            lastError = "该位置蜂窝完全不可达（\(failures)/\(rounds) 次失败）"
            progress = ""
            return
        }

        let avg = samples.reduce(0, +) / Double(samples.count)
        var j = 0.0
        if samples.count > 1 {
            for i in 1..<samples.count { j += abs(samples[i] - samples[i - 1]) }
            j /= Double(samples.count - 1)
        }
        let loss = Double(failures) / Double(rounds)

        spots.append(Spot(
            at: Date(),
            lat: loc.coordinate.latitude,
            lon: loc.coordinate.longitude,
            accuracy: loc.horizontalAccuracy,
            rat: rat,
            avgMs: avg,
            jitterMs: j,
            lossRate: loss,
            label: label.isEmpty ? "点 \(spots.count + 1)" : label
        ))
        spots.sort { $0.score < $1.score }
        progress = ""
    }

    func clear() {
        spots.removeAll()
    }

    var best: Spot? { spots.first }
    var worst: Spot? { spots.last }

    /// 平均水平，用来判断某个点是否值得换过去
    var meanScore: Double? {
        guard !spots.isEmpty else { return nil }
        return spots.map(\.score).reduce(0, +) / Double(spots.count)
    }

    private func currentLocation() async -> CLLocation? {
        await withCheckedContinuation { cont in
            let holder = LocationContinuation(cont)
            delegate.onLocation = { loc in
                holder.resume(loc)
            }
            lm.requestLocation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                holder.resume(nil)
            }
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
