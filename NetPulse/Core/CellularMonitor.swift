import Foundation
import CoreTelephony
import Observation

/// 蜂窝态势感知。
///
/// 公开 API 的边界（必须说清楚，否则会给出假数据）：
/// - 制式（RAT）：`serviceCurrentRadioAccessTechnology` 可读，公开
/// - 信号强度 dBm / ASU / RSRP：**无公开接口**。`CTSignalStrength` 属私有 API，
///   App Store 会拒，LiveContainer 也取不到。本工具不伪造数值。
/// - 载波聚合、频段、基站 ID：同样无公开通道。
///
/// 所以「信号好不好」只能用可测的替代指标：
/// 制式稳定性 + 蜂窝专线上的延迟/抖动/丢包 + 链路层质量 + 热降频状态。
@Observable
@MainActor
final class CellularMonitor {

    struct Service: Identifiable, Sendable, Equatable {
        let id: String
        var rat: String
        var ratRaw: String
        var carrier: String
        var mcc: String
        var mnc: String
        var isDataLine: Bool
    }

    struct RATEvent: Identifiable, Sendable, Equatable {
        let id = UUID()
        let from: String
        let to: String
        let at: Date
        var isDowngrade: Bool
    }

    private(set) var services: [Service] = []
    private(set) var dataServiceID: String?
    private(set) var events: [RATEvent] = []
    private(set) var restriction: CTCellularDataRestrictedState = .restrictedStateUnknown
    private(set) var thermal: ProcessInfo.ThermalState = .nominal
    private(set) var lastUpdated = Date()

    private let info = CTTelephonyNetworkInfo()
    private let delegate = TelephonyDelegate()
    private let cellData = CTCellularData()
    private var pollTask: Task<Void, Never>?
    private var thermalObserver: NSObjectProtocol?

    init() {
        delegate.onChange = { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        info.delegate = delegate

        cellData.cellularDataRestrictionDidUpdateNotifier = { [weak self] state in
            Task { @MainActor in self?.restriction = state }
        }
        restriction = cellData.restrictedState

        thermal = ProcessInfo.processInfo.thermalState
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.thermal = ProcessInfo.processInfo.thermalState
            }
        }

        refresh()
    }

    /// 轮询制式。CoreTelephony 的变更通知在 iOS 16+ 已弃用，delegate 只覆盖数据卡切换，
    /// 制式回落需要主动采样。
    func startPolling(interval: TimeInterval = 3) {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard let self else { return }
                self.refresh()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() {
        let dict = info.serviceCurrentRadioAccessTechnology ?? [:]
        let dataID = info.dataServiceIdentifier
        dataServiceID = dataID

        let providers = info.serviceSubscriberCellularProviders ?? [:]
        var out: [Service] = []

        for (key, raw) in dict {
            let carrier = providers[key]
            out.append(Service(
                id: key,
                rat: CellularInfo.describe(raw),
                ratRaw: raw,
                // CTCarrier 在 iOS 16.4+ 只返回 "--"，所以优先用 MCC/MNC 解码运营商
                carrier: CellularInfo.carrier(
                    mcc: carrier?.mobileCountryCode ?? "",
                    mnc: carrier?.mobileNetworkCode ?? ""
                )?.name ?? (carrier?.carrierName ?? "—"),
                mcc: carrier?.mobileCountryCode ?? "—",
                mnc: carrier?.mobileNetworkCode ?? "—",
                isDataLine: key == dataID
            ))
        }
        // 数据卡排最前
        out.sort { $0.isDataLine && !$1.isDataLine }

        // 制式变化检测：记录并判断是否为回落
        if let new = out.first(where: { $0.isDataLine }) ?? out.first {
            let old = services.first(where: { $0.isDataLine }) ?? services.first
            if let old, old.ratRaw != new.ratRaw {
                let down = CellularInfo.rank(new.ratRaw) < CellularInfo.rank(old.ratRaw)
                events.insert(RATEvent(from: old.rat, to: new.rat, at: Date(), isDowngrade: down), at: 0)
                if events.count > 20 { events.removeLast(events.count - 20) }
            }
        }

        services = out
        lastUpdated = Date()
    }

    // MARK: - 派生指标

    var dataLine: Service? {
        services.first(where: { $0.isDataLine }) ?? services.first
    }

    /// 当前是否为 5G（NR 或 NSA）
    var is5G: Bool {
        guard let raw = dataLine?.ratRaw else { return false }
        return raw == CTRadioAccessTechnologyNR || raw == CTRadioAccessTechnologyNRNSA
    }

    /// 5G NSA：5G 载波锚定在 LTE 上。锚点 LTE 弱时体验反而不如纯 LTE 稳定
    var isNSA: Bool {
        dataLine?.ratRaw == CTRadioAccessTechnologyNRNSA
    }

    /// 最近一段时间内的回落次数
    var downgradesRecent: Int {
        let cutoff = Date().addingTimeInterval(-600)
        return events.filter { $0.isDowngrade && $0.at > cutoff }.count
    }

    var restrictionText: String {
        switch restriction {
        case .notRestricted:        return "未受限"
        case .restricted:           return "已禁止"
        case .restrictedStateUnknown: return "未知"
        @unknown default:           return "未知"
        }
    }

    var thermalText: String {
        switch thermal {
        case .nominal:  return "正常"
        case .fair:     return "偏高"
        case .serious:  return "过热"
        case .critical: return "严重过热"
        @unknown default: return "未知"
        }
    }

    /// 热降频是否已经会影响调制解调器
    var thermalThrottling: Bool {
        thermal == .serious || thermal == .critical
    }
}

private final class TelephonyDelegate: NSObject, CTTelephonyNetworkInfoDelegate {
    var onChange: (() -> Void)?

    func dataServiceIdentifierDidChange(_ dataServiceIdentifier: String) {
        onChange?()
    }
}
