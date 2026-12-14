import SwiftUI

/// 蜂窝态势首页：制式、链路质量、回落历史、双卡、热状态
struct CellularView: View {
    let cellPath: CellularPathMonitor
    let cell: CellularMonitor
    let scanner: NodeScanner

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {

                    // 制式大字卡
                    Card(title: "当前制式") {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(cell.dataLine?.rat ?? "—")
                                .font(.system(size: 40, weight: .light))
                                .foregroundStyle(Theme.ink)
                            if cell.isNSA {
                                Text("NSA")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Theme.accent.opacity(0.12), in: Capsule())
                                    .foregroundStyle(Theme.accent)
                            }
                            Spacer()
                        }
                        Text(cell.dataLine.map { CellularInfo.explain($0.ratRaw) } ?? "未读取到蜂窝服务")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.sub)
                        if cell.downgradesRecent > 0 {
                            Divider().overlay(Theme.line)
                            KV(k: "10 分钟内回落", v: "\(cell.downgradesRecent) 次", highlight: true)
                        }
                    }

                    // 蜂窝链路层
                    Card(title: "蜂窝链路") {
                        VStack(spacing: 10) {
                            KV(k: "状态", v: cellPath.snapshot.statusText,
                               highlight: !cellPath.snapshot.isSatisfied)
                            KV(k: "链路质量", v: cellPath.snapshot.linkQualityText,
                               highlight: cellPath.snapshot.linkQualityRaw == "minimal")
                            if !cellPath.snapshot.unsatisfiedReason.isEmpty {
                                KV(k: "原因", v: cellPath.snapshot.unsatisfiedReason)
                            }
                            KV(k: "低数据模式", v: cellPath.snapshot.isConstrained ? "开启" : "关闭",
                               highlight: cellPath.snapshot.isConstrained)
                            KV(k: "IPv6", v: cellPath.snapshot.supportsIPv6 ? "支持" : "无")
                            KV(k: "DNS", v: cellPath.snapshot.supportsDNS ? "已配置" : "未配置")
                        }
                    }

                    // 蜂窝实测摘要
                    if let best = scanner.best, let avg = best.avg {
                        Card(title: "蜂窝实测 · \(scanner.scope.label)") {
                            HStack(spacing: 0) {
                                Metric(value: "\(Int(avg))", unit: "ms", label: "最优时延")
                                Metric(value: "\(Int(scanner.overallAvg ?? avg))", unit: "ms", label: "整体均值")
                                Metric(value: "\(Int(scanner.overallLoss * 100))", unit: "%", label: "整体丢包")
                            }
                            Divider().overlay(Theme.line)
                            KV(k: "最优目标", v: best.target.name)
                            KV(k: "探测方式", v: scanner.kind.label)
                        }
                    }

                    // 设备状态：热与权限
                    Card(title: "设备状态") {
                        VStack(spacing: 10) {
                            KV(k: "机身温度", v: cell.thermalText, highlight: cell.thermalThrottling)
                            KV(k: "本应用蜂窝数据", v: cell.restrictionText,
                               highlight: cell.restriction == .restricted)
                        }
                        if cell.thermalThrottling {
                            Text("热降频已影响调制解调器，测量值会偏悲观。")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.accent)
                        }
                    }

                    // 双卡
                    if cell.services.count > 1 {
                        Card(title: "SIM 卡") {
                            VStack(spacing: 0) {
                                ForEach(Array(cell.services.enumerated()), id: \.element.id) { idx, s in
                                    if idx > 0 { Divider().overlay(Theme.line).padding(.vertical, 10) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(s.carrier)
                                                    .font(.system(size: 15, weight: .medium))
                                                    .foregroundStyle(Theme.ink)
                                                if s.isDataLine {
                                                    Text("数据")
                                                        .font(.system(size: 10, weight: .medium))
                                                        .padding(.horizontal, 5).padding(.vertical, 2)
                                                        .background(Theme.accent.opacity(0.12), in: Capsule())
                                                        .foregroundStyle(Theme.accent)
                                                }
                                            }
                                            Text("\(s.rat) · MCC \(s.mcc) MNC \(s.mnc)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(Theme.sub)
                                        }
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }

                    // 制式变化历史
                    if !cell.events.isEmpty {
                        Card(title: "制式变化") {
                            VStack(spacing: 8) {
                                ForEach(cell.events.prefix(8)) { e in
                                    HStack(spacing: 8) {
                                        Text(e.isDowngrade ? "回落" : "回升")
                                            .font(.system(size: 11, weight: .medium))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(
                                                (e.isDowngrade ? Theme.accent : Color(hex: 0x2E9E5B)).opacity(0.12),
                                                in: Capsule()
                                            )
                                            .foregroundStyle(e.isDowngrade ? Theme.accent : Color(hex: 0x2E9E5B))
                                        Text("\(e.from) → \(e.to)")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Theme.ink)
                                        Spacer()
                                        Text(e.at.formatted(date: .omitted, time: .standard))
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.sub)
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                    }

                    Card(title: "说明") {
                        Text("iOS 不提供公开的蜂窝信号强度（dBm / RSRP）接口，本工具不显示该数值。信号质量由制式稳定性、蜂窝专线实测时延/抖动/丢包、链路层质量共同反映。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("蜂窝")
            .refreshable {
                cell.refresh()
            }
        }
    }
}
