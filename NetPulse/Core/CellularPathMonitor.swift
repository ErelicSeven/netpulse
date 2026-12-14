import Foundation
import Network
import Observation

/// 只观察蜂窝链路的 NWPath。
/// 系统默认路径在有 Wi-Fi 时走 Wi-Fi，linkQuality / isConstrained 反映的是 Wi-Fi 的状态，
/// 跟流量信号无关。必须用 requiredInterfaceType 单独订阅蜂窝路径。
@Observable
@MainActor
final class CellularPathMonitor {

    struct Snapshot: Sendable, Equatable {
        var isSatisfied = false
        var statusText = "检测中"
        var linkQualityText = "未知"
        var linkQualityRaw = "unknown"
        var isExpensive = false
        var isConstrained = false
        var isUltraConstrained = false
        var supportsIPv4 = false
        var supportsIPv6 = false
        var supportsDNS = false
        var unsatisfiedReason = ""
        var updatedAt = Date()
    }

    private(set) var snapshot = Snapshot()
    private let monitor = NWPathMonitor(requiredInterfaceType: .cellular)
    private let queue = DispatchQueue(label: "netpulse.cellular.path")
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let s = Self.makeSnapshot(path)
            Task { @MainActor in self?.snapshot = s }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        guard started else { return }
        started = false
        monitor.cancel()
    }

    nonisolated private static func makeSnapshot(_ path: NWPath) -> Snapshot {
        var s = Snapshot()
        s.isSatisfied = path.status == .satisfied
        s.statusText = describe(path.status)
        s.isExpensive = path.isExpensive
        s.isConstrained = path.isConstrained
        s.supportsIPv4 = path.supportsIPv4
        s.supportsIPv6 = path.supportsIPv6
        s.supportsDNS = path.supportsDNS
        s.updatedAt = Date()

        if #available(iOS 26.0, *) {
            s.isUltraConstrained = path.isUltraConstrained
            s.linkQualityRaw = String(describing: path.linkQuality)
            s.linkQualityText = describeQuality(path.linkQuality)
            if path.status != .satisfied {
                s.unsatisfiedReason = String(describing: path.unsatisfiedReason)
            }
        }
        return s
    }

    nonisolated private static func describe(_ status: NWPath.Status) -> String {
        switch status {
        case .satisfied:          return "已连接"
        case .unsatisfied:        return "受限"
        case .requiresConnection: return "需要连接"
        @unknown default:         return "未知"
        }
    }

    @available(iOS 26.0, *)
    nonisolated private static func describeQuality(_ q: NWPath.LinkQuality) -> String {
        switch q {
        case .good:     return "良好"
        case .moderate: return "中等"
        case .minimal:  return "极差"
        case .unknown:  return "未知"
        @unknown default: return "未知"
        }
    }
}
