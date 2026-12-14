import Foundation
import Network

/// 保证续体只被 resume 一次
final class AtomicFlag: @unchecked Sendable {
    private var flag = false
    private let lock = NSLock()

    /// 首次调用返回 true，之后返回 false
    func testAndSet() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if flag { return false }
        flag = true
        return true
    }
}

/// 单次探测结果，附带实际使用的物理接口。
/// 记录接口是必要的：选了「仅蜂窝」却发现流量走了 Wi-Fi，测量就是无效的。
struct ProbeSample: Sendable {
    let outcome: ProbeOutcome
    let isCellular: Bool
    let isWiFi: Bool

    static func failed(_ o: ProbeOutcome) -> ProbeSample {
        ProbeSample(outcome: o, isCellular: false, isWiFi: false)
    }
}

/// 基于 NWConnection 的握手计时器。
/// 计时从 `start()` 到 `.ready`，即「建连完成」耗时：
/// TCP 场景是三次握手，TLS 场景包含握手，QUIC 场景是 1-RTT 建连。
enum LatencyProbe {

    static func measure(
        host: String,
        port: UInt16,
        kind: ProbeKind,
        scope: ScanScope = .any,
        timeout: TimeInterval = 3.0
    ) async -> ProbeSample {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            return .failed(.failure("端口无效"))
        }
        let params = makeParameters(kind: kind)
        // 强制指定物理接口：这是区分「蜂窝链路」与「Wi-Fi 链路」的唯一可靠手段
        if let itf = scope.interfaceType {
            params.requiredInterfaceType = itf
        }

        let queue = DispatchQueue(label: "netpulse.probe.\(kind.rawValue)")
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)

        return await withCheckedContinuation { cont in
            let once = AtomicFlag()
            let start = DispatchTime.now().uptimeNanoseconds

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ns = DispatchTime.now().uptimeNanoseconds &- start
                    let path = conn.currentPath
                    if once.testAndSet() {
                        cont.resume(returning: ProbeSample(
                            outcome: .success(ms: Double(ns) / 1_000_000),
                            isCellular: path?.usesInterfaceType(.cellular) ?? false,
                            isWiFi: path?.usesInterfaceType(.wifi) ?? false
                        ))
                    }
                    conn.cancel()
                case .failed(let err):
                    if once.testAndSet() {
                        cont.resume(returning: .failed(.failure(err.localizedDescription)))
                    }
                    conn.cancel()
                case .waiting:
                    // 蜂窝调制解调器唤醒期间的正常中间态，不能提前判失败，交给超时兜底
                    break
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                if once.testAndSet() {
                    cont.resume(returning: .failed(.timeout))
                }
                conn.cancel()
            }
        }
    }

    private static func makeParameters(kind: ProbeKind) -> NWParameters {
        switch kind {
        case .quic:
            let quic = NWProtocolQUIC.Options()
            quic.alpn = ["h3"]
            return NWParameters(quic: quic)
        case .tls:
            let p = NWParameters.tls
            tuneTCP(p)
            return p
        case .tcp:
            let p = NWParameters.tcp
            tuneTCP(p)
            return p
        }
    }

    /// 关掉 Nagle、打开 TCP Fast Open，省掉一个 RTT 的小包等待
    private static func tuneTCP(_ p: NWParameters) {
        p.allowFastOpen = true
        if let tcp = p.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
            tcp.enableFastOpen = true
            tcp.connectionTimeout = 3
        }
    }
}
