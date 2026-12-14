import SwiftUI

struct AdviceView: View {
    let cellPath: CellularPathMonitor
    let cell: CellularMonitor
    let scanner: NodeScanner
    let dns: DNSViewModel
    let applier: DNSProfileApplier
    let mapper: SignalMapper

    private var items: [Recommendation] {
        RouteAdvisor.build(
            cellPath: cellPath.snapshot,
            cell: cell,
            scanner: scanner,
            dnsBest: dns.best,
            dnsGain: dns.gainMs,
            dohActive: applier.activeURL,
            spots: mapper.spots
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if items.isEmpty {
                        Card(title: "暂无建议") {
                            Text("先到「探测」页跑一次扫描，再到「解析」页跑一次 DNS 竞速。数据齐了才能给出有依据的判断。")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.sub)
                        }
                    } else {
                        ForEach(items) { r in
                            AdviceCard(rec: r, applier: applier, dns: dns)
                        }
                    }

                    Card(title: "数据来源") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("制式：CoreTelephony 公开接口")
                            Text("链路质量：Network 框架 linkQuality（iOS 26+）")
                            Text("时延/抖动/丢包：强制蜂窝接口的实测握手")
                            Text("信号强度 dBm：iOS 无公开接口，App 读不到")
                            Text("真实 RSRP / RSRQ / SINR：由系统工程模式读出，在「测绘」页录入")
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("建议")
        }
    }
}

private struct AdviceCard: View {
    let rec: Recommendation
    let applier: DNSProfileApplier
    let dns: DNSViewModel

    @State private var applying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(rec.level.tag)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(rec.level.color.opacity(0.12), in: Capsule())
                    .foregroundStyle(rec.level.color)
                Text(rec.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
            }

            Text(rec.detail)
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub)

            if let path = rec.settingsPath {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11))
                    Text(path)
                        .font(.system(size: 12))
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if rec.isDoHAction, let best = dns.best {
                Button {
                    Task {
                        applying = true
                        _ = await applier.applyDoH(url: best.resolver.dohURL)
                        applying = false
                    }
                } label: {
                    HStack {
                        if applying { ProgressView().tint(.white) }
                        Text("下发 \(best.resolver.name)")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(.white)
                }
                .disabled(applying)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
