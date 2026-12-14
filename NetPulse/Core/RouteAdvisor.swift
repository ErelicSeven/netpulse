import Foundation
import CoreTelephony

/// 把实测数据翻译成可执行动作。
/// 规则全部来自测量结果，不给没有依据的"优化建议"。
/// 标 MainActor：入参都是 @MainActor 的监测对象。
@MainActor
enum RouteAdvisor {

    static func build(
        cellPath: CellularPathMonitor.Snapshot,
        cell: CellularMonitor,
        scanner: NodeScanner,
        dnsBest: DoHResult?,
        dnsGain: Double?,
        dohActive: String?,
        mapper: SignalMapper
    ) -> [Recommendation] {
        var out: [Recommendation] = []
        let spots = mapper.spots

        // MARK: - 1. 蜂窝链路是否可用

        if !cellPath.isSatisfied {
            out.append(.init(
                level: .critical,
                title: "蜂窝链路不可用",
                detail: cellPath.unsatisfiedReason.isEmpty
                    ? "系统未建立蜂窝数据路径。检查是否开了飞行模式、欠费、或该卡未启用数据。"
                    : "原因：\(cellPath.unsatisfiedReason)。",
                settingsPath: "设置 › 蜂窝网络"
            ))
            return out
        }

        // MARK: - 2. 蜂窝数据权限
        //
        // CTCellularData 在侧载容器（LiveContainer 等）里返回的是宿主 App 的权限状态，
        // 不代表本应用。而且容器宿主在「设置 › 蜂窝网络」里没有独立开关。
        // 所以必须用蜂窝路径的实际连通性交叉校验：路径通，就说明权限不是问题。

        if cell.restriction == .restricted {
            if cellPath.isSatisfied {
                out.append(.init(
                    level: .info,
                    title: "蜂窝数据权限读数不可信",
                    detail: "系统报告本应用蜂窝数据被禁，但蜂窝路径实测是通的。这是侧载容器的读数偏差，不是真实限制，无需处理。",
                    settingsPath: nil
                ))
            } else {
                out.append(.init(
                    level: .critical,
                    title: "蜂窝数据被禁止",
                    detail: "系统拒绝了蜂窝流量且路径确实不通。在「设置 › 蜂窝网络」里找到承载本应用的宿主 App，打开它的蜂窝数据开关。",
                    settingsPath: "设置 › 蜂窝网络"
                ))
            }
        }

        // MARK: - 3. 热降频

        if cell.thermalThrottling {
            out.append(.init(
                level: .critical,
                title: "设备过热（\(cell.thermalText)）",
                detail: "热降频会直接压低调制解调器速率，信号读数会失真。先降温再测。",
                settingsPath: "取下保护壳，暂停高负载应用"
            ))
        } else if cell.thermal == .fair {
            out.append(.init(
                level: .warn,
                title: "机身温度偏高",
                detail: "继续跑负载可能触发降频，测量结果会偏悲观。",
                settingsPath: nil
            ))
        }

        // MARK: - 4. 制式与回落

        if let line = cell.dataLine {
            if line.ratRaw == CTRadioAccessTechnologyNRNSA {
                out.append(.init(
                    level: .warn,
                    title: "5G NSA 锚点不稳",
                    detail: "5G 载波锚定在 LTE 上，锚点信号弱时会被释放，表现为时延突增。可对比锁定 LTE 的效果。",
                    settingsPath: "设置 › 蜂窝网络 › 语音与数据 › 选 LTE"
                ))
            } else if line.ratRaw == CTRadioAccessTechnologyLTE {
                out.append(.init(
                    level: .info,
                    title: "当前停在 LTE",
                    detail: "若你所在区域有 5G 覆盖却停在 LTE，说明 5G 信号不足或被手动关闭。",
                    settingsPath: "设置 › 蜂窝网络 › 语音与数据"
                ))
            } else if CellularInfo.rank(line.ratRaw) <= 3 {
                out.append(.init(
                    level: .critical,
                    title: "制式过旧（\(line.rat)）",
                    detail: "已退网或仅作语音兜底，数据体验不可用。位置或基站覆盖问题。",
                    settingsPath: "换位置，或联系运营商确认覆盖"
                ))
            } else {
                out.append(.init(
                    level: .good,
                    title: "制式 \(line.rat)",
                    detail: CellularInfo.explain(line.ratRaw),
                    settingsPath: nil
                ))
            }
        }

        if cell.downgradesRecent > 0 {
            out.append(.init(
                level: cell.downgradesRecent >= 3 ? .critical : .warn,
                title: "10 分钟内回落 \(cell.downgradesRecent) 次",
                detail: "制式在高低档之间反复切换，这是信号边缘区的典型特征。锁定低一档制式会更稳。",
                settingsPath: "设置 › 蜂窝网络 › 语音与数据 › 选 LTE"
            ))
        }

        // MARK: - 5. 链路层质量（iOS 26 才有）

        switch cellPath.linkQualityRaw {
        case "minimal":
            out.append(.init(
                level: .critical,
                title: "蜂窝链路质量极差",
                detail: "链路层已不足以支撑稳定吞吐。摘掉保护壳、换到靠窗或开阔位置。",
                settingsPath: nil
            ))
        case "moderate":
            out.append(.init(
                level: .warn,
                title: "蜂窝链路质量中等",
                detail: "建议用 QUIC 建连、减少并发，避免大包重传。",
                settingsPath: nil
            ))
        case "good":
            out.append(.init(
                level: .good,
                title: "蜂窝链路质量良好",
                detail: "链路层可支撑高并发与多路复用。",
                settingsPath: nil
            ))
        default:
            break
        }

        // MARK: - 6. 低数据模式

        if cellPath.isUltraConstrained {
            out.append(.init(
                level: .critical,
                title: "超低数据模式开启",
                detail: "系统会主动抑制大包与预取，延迟被动抬高。",
                settingsPath: "设置 › 蜂窝网络 › 数据用量 › 关闭低数据模式"
            ))
        } else if cellPath.isConstrained {
            out.append(.init(
                level: .warn,
                title: "低数据模式开启",
                detail: "后台流量与预取被抑制，表现为加载变慢。",
                settingsPath: "设置 › 蜂窝网络 › 数据用量 › 关闭低数据模式"
            ))
        }

        if !cellPath.supportsIPv6 {
            out.append(.init(
                level: .info,
                title: "蜂窝无 IPv6",
                detail: "双栈竞速退化，跨境访问会多走一层 NAT。属运营商侧配置。",
                settingsPath: nil
            ))
        }

        // MARK: - 7. 蜂窝实测

        if let note = scanner.fallbackNote {
            out.append(.init(
                level: .warn,
                title: "探测已回退默认路由",
                detail: note,
                settingsPath: nil
            ))
        }

        let reachable = scanner.stats.filter { $0.avg != nil }

        if scanner.scope == .cellular && !scanner.scopeHonored && !scanner.stats.isEmpty {
            out.append(.init(
                level: .warn,
                title: "探测没走蜂窝",
                detail: "指定了仅蜂窝，但样本多数走了 Wi-Fi，这轮结果反映的不是流量链路。重跑一次。",
                settingsPath: nil
            ))
        }

        if let best = reachable.first, let avg = best.avg {
            let jitter = best.jitter ?? 0
            let loss = best.lossRate
            if loss > 0.2 {
                out.append(.init(
                    level: .critical,
                    title: "蜂窝丢包 \(Int(loss * 100))%",
                    detail: "丢包率过高，TCP 会反复重传，延迟被成倍放大。这是信号弱的核心表现。",
                    settingsPath: nil
                ))
            } else if jitter > 40 {
                out.append(.init(
                    level: .warn,
                    title: "蜂窝抖动 \(Int(jitter))ms",
                    detail: "抖动偏大，实时业务（语音、游戏）会明显卡顿。",
                    settingsPath: nil
                ))
            } else if avg > 150 {
                out.append(.init(
                    level: .warn,
                    title: "蜂窝时延偏高 \(Int(avg))ms",
                    detail: "国内节点正常应在 30-80ms。偏高说明空口质量差或基站负载高。",
                    settingsPath: nil
                ))
            } else {
                out.append(.init(
                    level: .good,
                    title: "蜂窝时延 \(Int(avg))ms",
                    detail: "最优目标 \(best.target.name)，抖动 \(Int(jitter))ms，丢包 \(Int(loss * 100))%。",
                    settingsPath: nil
                ))
            }
        } else if !scanner.stats.isEmpty {
            out.append(.init(
                level: .critical,
                title: "蜂窝全部目标不可达",
                detail: "所有探测目标均失败。确认蜂窝数据已开启且未欠费。",
                settingsPath: "设置 › 蜂窝网络"
            ))
        }

        // 国内 vs 海外：判断是否跨境瓶颈
        let domestic = reachable.filter { $0.target.region == "国内" }.compactMap(\.avg)
        let overseas = reachable.filter { $0.target.region == "海外" }.compactMap(\.avg)
        if let d = domestic.min(), let o = overseas.min(), o > d * 3, d > 0 {
            out.append(.init(
                level: .warn,
                title: "跨境链路偏慢",
                detail: "海外 \(Int(o))ms vs 国内 \(Int(d))ms，差 \(Int(o / d)) 倍。属出口瓶颈，非信号问题。",
                settingsPath: nil
            ))
        }

        // MARK: - 8. DNS

        if let g = dnsGain, let best = dnsBest, let bms = best.ms, g > 15 {
            let sys = Int(g + bms)
            out.append(.init(
                level: .good,
                title: "\(best.resolver.name) 快 \(Int(g))ms",
                detail: "系统解析 \(sys)ms，该 DoH \(Int(bms))ms。运营商 DNS 在蜂窝下常被劫持或限速，下发后可全系统生效。",
                settingsPath: nil,
                isDoHAction: true
            ))
        } else if let g = dnsGain, g < -15 {
            out.append(.init(
                level: .info,
                title: "系统解析更快",
                detail: "运营商 DNS 比最快 DoH 快 \(Int(-g))ms，无需更换。",
                settingsPath: nil
            ))
        }

        if let active = dohActive, let best = dnsBest, active != best.resolver.dohURL,
           let g = dnsGain, g > 15 {
            out.append(.init(
                level: .warn,
                title: "当前 DoH 非最优",
                detail: "正在用 \(active)，但 \(best.resolver.name) 更快。",
                settingsPath: nil,
                isDoHAction: true
            ))
        }

        // MARK: - 9. 实地测绘

        if spots.count >= 2, let best = spots.first, let worst = spots.last,
           worst.score > best.score * 2 {
            out.append(.init(
                level: .good,
                title: "信号差异明显，值得挪位置",
                detail: "最好「\(best.label)」\(best.summary)；最差「\(worst.label)」\(worst.summary)。",
                settingsPath: "到「测绘」页看具体点位"
            ))
        }

        // MARK: - 10. 运营商差距（同屋不同网）

        if let gap = mapper.carrierGap {
            let d = Int(gap.worse.bestRsrp! - gap.better.bestRsrp!)
            out.append(.init(
                level: .critical,
                title: "\(gap.better.carrier) 比 \(gap.worse.carrier) 强 \(d)dB",
                detail: "同环境下 \(gap.better.carrier) 最好 RSRP \(Int(gap.better.bestRsrp!))dBm，"
                    + "\(gap.worse.carrier) 只有 \(Int(gap.worse.bestRsrp!))dBm。"
                    + "这已经超出手机硬件差异的范围，更可能是运营商覆盖或频段差别。换数据卡比换手机有用。",
                settingsPath: "设置 › 蜂窝网络 › 切换数据卡"
            ))
        }

        // MARK: - 11. 频段穿透

        if let worstBand = spots.compactMap(\.bandInfo).max(by: { $0.penetration < $1.penetration }),
           worstBand.penetration >= 4 {
            out.append(.init(
                level: .warn,
                title: "当前频段穿墙差（Band \(worstBand.band) · \(worstBand.freq)）",
                detail: "\(worstBand.note)。室内边缘区就是这个频段拖后腿。"
                    + "靠近窗边或换到低频覆盖好的位置，RSRP 会明显改善。",
                settingsPath: nil
            ))
        }

        // MARK: - 12. 运营商室内特性

        if let s = spots.first(where: { $0.hasRadio && !$0.plmn.isEmpty }),
           let c = CellularInfo.carrier(plmn: s.plmn) {
            out.append(.init(
                level: .info,
                title: "\(c.name) 室内覆盖特性",
                detail: "\(c.indoorNote)。低频段：\(c.lowBands)。",
                settingsPath: nil
            ))
        }

        // MARK: - 13. 真实信号读数

        let hasRadio = spots.contains { $0.hasRadio }
        if !hasRadio {
            out.append(.init(
                level: .info,
                title: "想要真实信号数值，用工程模式",
                detail: "iOS 不给 App 开放 dBm 接口，但系统自带的工程模式能读 RSRP / RSRQ / SINR / 频段。读完到「测绘」页录入，App 会按真实空口信号排序，并能对比不同运营商。",
                settingsPath: "到「工程」页"
            ))
        }

        return out
    }
}
