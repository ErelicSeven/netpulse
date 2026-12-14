import Foundation
import NetworkExtension
import Observation

/// 系统级加密 DNS 下发。
/// 这是本工程里唯一「真正改动系统网络行为」的通道：
/// NEDNSSettingsManager 写入 DoH 配置后，用户在设置里启用即可全系统生效，
/// 绕开运营商劫持与慢解析。
/// 需要 Network Extensions entitlement 中的 dns-settings 能力。
@Observable
@MainActor
final class DNSProfileApplier {

    private(set) var isEnabled = false
    private(set) var activeURL: String?
    private(set) var lastError: String?
    private(set) var busy = false

    private let manager = NEDNSSettingsManager.shared()

    func refresh() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            manager.loadFromPreferences { [weak self] err in
                Task { @MainActor in
                    guard let self else { cont.resume(); return }
                    if let err { self.lastError = err.localizedDescription }
                    self.isEnabled = self.manager.isEnabled
                    if let s = self.manager.dnsSettings as? NEDNSOverHTTPSSettings {
                        self.activeURL = s.serverURL?.absoluteString
                    } else if let s = self.manager.dnsSettings as? NEDNSOverTLSSettings {
                        self.activeURL = s.serverName
                    } else {
                        self.activeURL = nil
                    }
                    cont.resume()
                }
            }
        }
    }

    /// 下发 DoH 配置。matchAll = true 时接管全部域名解析。
    func applyDoH(url: String, matchAll: Bool = true) async -> Bool {
        busy = true
        defer { busy = false }

        let loaded = await load()
        guard loaded else { return false }

        guard let parsed = URL(string: url) else {
            lastError = "URL 无效"
            return false
        }
        let settings = NEDNSOverHTTPSSettings(servers: [parsed.host ?? url])
        settings.serverURL = parsed
        settings.matchDomains = matchAll ? [""] : []

        manager.dnsSettings = settings
        let saved = await save()
        if saved {
            activeURL = url
            isEnabled = manager.isEnabled
        }
        return saved
    }

    func disable() async -> Bool {
        busy = true
        defer { busy = false }
        guard await load() else { return false }
        manager.dnsSettings = nil
        let ok = await save()
        if ok { activeURL = nil }
        return ok
    }

    private func load() async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            manager.loadFromPreferences { [weak self] err in
                Task { @MainActor in
                    if let err { self?.lastError = err.localizedDescription }
                    cont.resume(returning: err == nil)
                }
            }
        }
    }

    private func save() async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            manager.saveToPreferences { [weak self] err in
                Task { @MainActor in
                    if let err { self?.lastError = err.localizedDescription }
                    cont.resume(returning: err == nil)
                }
            }
        }
    }
}
