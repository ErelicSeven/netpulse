import SwiftUI

struct ProbeView: View {
    let scanner: NodeScanner

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {

                    Card(title: "走哪条链路") {
                        Picker("", selection: Binding(
                            get: { scanner.scope },
                            set: { scanner.setScope($0) }
                        )) {
                            ForEach(ScanScope.allCases) { s in
                                Text(s.label).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(scanner.scope.note)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }

                    Card(title: "探测方式") {
                        Picker("", selection: Binding(
                            get: { scanner.kind },
                            set: { scanner.setKind($0) }
                        )) {
                            ForEach(ProbeKind.allCases) { k in
                                Text(k.label).tag(k)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(scanner.kind.note)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }

                    Button {
                        Task { await scanner.scan() }
                    } label: {
                        HStack {
                            if scanner.isRunning {
                                ProgressView().tint(.white)
                                Text("扫描中 \(Int(scanner.progress * 100))%")
                            } else {
                                Text("开始扫描")
                            }
                        }
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .disabled(scanner.isRunning)

                    if let note = scanner.fallbackNote {
                        Card(title: "已回退默认路由") {
                            Text(note)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.accent)
                        }
                    }

                    if !scanner.stats.isEmpty {
                        if scanner.scope != .any && !scanner.scopeHonored {
                            Card(title: "链路校验失败") {
                                Text("指定了「\(scanner.scope.label)」，但样本多数走了别的链路。这轮数据不代表目标链路，请重跑。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.accent)
                            }
                        }

                        Card(title: "结果 · 按综合评分排序") {
                            VStack(spacing: 0) {
                                ForEach(Array(scanner.stats.enumerated()), id: \.element.id) { idx, s in
                                    if idx > 0 { Divider().overlay(Theme.line).padding(.vertical, 10) }
                                    NodeRow(stat: s, rank: idx + 1)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("探测")
        }
    }
}

private struct NodeRow: View {
    let stat: NodeStat
    let rank: Int

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(rank == 1 ? Theme.accent : Theme.sub)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(stat.target.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("\(stat.target.region) · \(stat.target.host)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
            }

            Spacer()

            if let avg = stat.avg {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(Int(avg)) ms")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(rank == 1 ? Theme.accent : Theme.ink)
                        .monospacedDigit()
                    Text("抖动 \(Int(stat.jitter ?? 0)) · 丢包 \(Int(stat.lossRate * 100))%")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .monospacedDigit()
                }
            } else {
                Text("不可达")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
            }
        }
    }
}
