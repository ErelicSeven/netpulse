import SwiftUI
import UIKit

/// 系统工程模式入口与读数指南。
///
/// iOS 不给 App 开放蜂窝信号强度 API，App 读不到 dBm。
/// 但系统自带 Field Test 能读 RSRP / RSRQ / SINR——这是 iPhone 上唯一真实的空口信号读数。
/// 本页负责把它打开、教用户怎么读，读完去「测绘」页录入。
struct FieldTestView: View {
    @State private var copied = false

    private let code = "*3001#12345#*"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {

                    Card(title: "打开工程模式") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(code)
                                .font(.system(size: 30, weight: .light, design: .monospaced))
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 8)

                            Button {
                                dial()
                            } label: {
                                Text("拨号进入")
                                    .font(.system(size: 15, weight: .medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .foregroundStyle(.white)
                            }

                            Button {
                                UIPasteboard.general.string = code
                                copied = true
                            } label: {
                                Text(copied ? "已复制" : "复制拨号码")
                                    .font(.system(size: 14))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.line, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(Theme.ink)
                            }

                            Text("拨号不产生通话费用。若拨号无反应：打开「快捷指令」→ 新建 → 搜索「打开 App」→ 选择「Field Test」运行。")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.sub)
                        }
                    }

                    Card(title: "怎么读 RSRP") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("RSRP 是 5G/LTE 的参考信号接收功率，单位 dBm，越接近 0 越好。")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.sub)
                            BandRow(label: "优质", range: "≥ -95 dBm", good: true)
                            BandRow(label: "良好", range: "-95 ~ -105", good: true)
                            BandRow(label: "一般", range: "-105 ~ -115", good: false)
                            BandRow(label: "弱信号", range: "< -115 dBm", good: false)
                        }
                    }

                    Card(title: "怎么读 RSRQ 与 SINR") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("RSRQ 反映信号质量（干扰与负载），SINR 是信噪比。RSRP 高但 SINR 低，说明信号强但干扰大，实际体验照样差。")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.sub)
                            BandRow(label: "RSRQ 优质", range: "≥ -10 dB", good: true)
                            BandRow(label: "RSRQ 差", range: "< -15 dB", good: false)
                            BandRow(label: "SINR 优秀", range: "≥ 20 dB", good: true)
                            BandRow(label: "SINR 差", range: "< 0 dB", good: false)
                        }
                    }

                    Card(title: "怎么用它找信号") {
                        VStack(alignment: .leading, spacing: 8) {
                            StepRow(n: 1, text: "先关掉 Wi-Fi，否则读数可能不是蜂窝")
                            StepRow(n: 2, text: "进入工程模式，等几秒让读数稳定")
                            StepRow(n: 3, text: "走到某个位置，记下 RSRP / RSRQ / SINR")
                            StepRow(n: 4, text: "到「测绘」页选「录入读数」，填进去并打位置标签")
                            StepRow(n: 5, text: "换几个位置重复，App 会按真实信号排序，告诉你站哪儿最好")
                        }
                    }

                    Card(title: "为什么 App 不直接读") {
                        Text("iOS 没有公开的蜂窝信号强度 API。CTSignalStrength 属私有接口，App Store 会拒，LiveContainer 里也取不到。所以真实数值只能由系统工程模式读出，App 负责记录、排序、对比。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("工程")
        }
    }

    private func dial() {
        // # 必须百分号编码，否则 URL 会被截断
        guard let url = URL(string: "tel:*3001%2312345%23*") else { return }
        UIApplication.shared.open(url)
    }
}

private struct BandRow: View {
    let label: String
    let range: String
    let good: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text(range)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(good ? Color(hex: 0x2E9E5B) : Theme.accent)
                .monospacedDigit()
        }
    }
}

private struct StepRow: View {
    let n: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.sub)
                .frame(width: 16)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.ink)
            Spacer()
        }
    }
}
