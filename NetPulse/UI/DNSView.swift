import SwiftUI

struct DNSView: View {
    let dns: DNSViewModel
    let applier: DNSProfileApplier

    @State private var domainInput = ""
    @State private var applying = false
    @State private var applyMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {

                    Card(title: "测试域名") {
                        TextField("www.apple.com.cn", text: $domainInput)
                            .font(.system(size: 14))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onSubmit {
                                dns.setDomain(domainInput)
                                Task { await dns.run() }
                            }
                    }

                    Button {
                        dns.setDomain(domainInput.isEmpty ? dns.domain : domainInput)
                        Task { await dns.run() }
                    } label: {
                        HStack {
                            if dns.isRunning {
                                ProgressView().tint(.white)
                                Text("竞速中")
                            } else {
                                Text("DNS 竞速")
                            }
                        }
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .disabled(dns.isRunning)

                    if let sys = dns.systemMs {
                        Card(title: "基线 · 系统解析") {
                            VStack(spacing: 10) {
                                KV(k: "耗时", v: "\(Int(sys)) ms")
                                KV(k: "返回地址", v: dns.systemIPs.isEmpty ? "无" : "\(dns.systemIPs.count) 个")
                            }
                            if let g = dns.gainMs {
                                Divider().overlay(Theme.line)
                                Text(g > 0
                                     ? "最快 DoH 比系统快 \(Int(g))ms，值得下发。"
                                     : "系统解析更快，快 \(Int(-g))ms。无需更换。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(g > 15 ? Color(hex: 0x2E9E5B) : Theme.sub)
                            }
                        }
                    }

                    if !dns.results.isEmpty {
                        Card(title: "DoH 竞速结果") {
                            VStack(spacing: 0) {
                                ForEach(Array(dns.results.enumerated()), id: \.element.id) { idx, r in
                                    if idx > 0 { Divider().overlay(Theme.line).padding(.vertical, 10) }
                                    DoHRow(result: r, isBest: r.id == dns.best?.id)
                                }
                            }
                        }

                        if let best = dns.best, let url = URL(string: best.resolver.dohURL) {
                            Button {
                                Task {
                                    applying = true
                                    let ok = await applier.applyDoH(url: url.absoluteString)
                                    applying = false
                                    applyMessage = ok
                                        ? "已写入配置。到「设置 › 通用 › VPN与设备管理 › DNS」里启用后生效。"
                                        : "写入失败：\(applier.lastError ?? "未知错误")。需要 Network Extensions 授权。"
                                }
                            } label: {
                                HStack {
                                    if applying || applier.busy {
                                        ProgressView().tint(.white)
                                    }
                                    Text("下发 \(best.resolver.name)")
                                }
                                .font(.system(size: 15, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .disabled(applying || applier.busy)
                        }
                    }

                    if let msg = applyMessage {
                        Card(title: "下发结果") {
                            Text(msg)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.ink)
                        }
                    }

                    Card(title: "当前系统配置") {
                        VStack(spacing: 10) {
                            KV(k: "加密 DNS", v: applier.isEnabled ? "已启用" : "未启用",
                               highlight: applier.isEnabled)
                            KV(k: "配置地址", v: applier.activeURL ?? "—")
                        }
                        if applier.isEnabled {
                            Button {
                                Task { _ = await applier.disable() }
                            } label: {
                                Text("移除配置")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(.top, 4)
                        }
                    }

                    Card(title: "为什么要换 DNS") {
                        Text("运营商 DNS 在蜂窝网络下经常被劫持、限速或返回跨省节点，解析本身就可能吃掉 100ms 以上。加密 DNS 绕开本地劫持，且能按实测选最快的那个。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("解析")
            .onAppear { domainInput = dns.domain }
        }
    }
}

private struct DoHRow: View {
    let result: DoHResult
    let isBest: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(result.resolver.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(result.resolver.dohURL)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if let ms = result.ms, result.ok {
                Text("\(Int(ms)) ms")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isBest ? Color(hex: 0x2E9E5B) : Theme.ink)
                    .monospacedDigit()
            } else {
                Text(result.error ?? "失败")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
            }
        }
    }
}
