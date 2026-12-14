import Foundation
import CoreTelephony

/// 蜂窝制式、PLMN、频段的解读。
/// 注意：公开 API 只给制式，不给 dBm / RSRP——
/// 真实信号数值要靠系统「工程模式」读出，App 负责解读。
enum CellularInfo {

    // MARK: - 制式

    /// 制式优劣排序，数值越高越先进。用于判断「回落」
    static func rank(_ tech: String) -> Int {
        switch tech {
        case CTRadioAccessTechnologyNR:     return 7
        case CTRadioAccessTechnologyNRNSA:  return 6
        case CTRadioAccessTechnologyLTE:    return 5
        case CTRadioAccessTechnologyHSDPA:  return 4
        case CTRadioAccessTechnologyHSUPA:  return 4
        case CTRadioAccessTechnologyWCDMA:  return 3
        case CTRadioAccessTechnologyeHRPD:  return 2
        case CTRadioAccessTechnologyCDMA1x: return 1
        case CTRadioAccessTechnologyEdge:   return 1
        case CTRadioAccessTechnologyGPRS:   return 0
        default: return -1
        }
    }

    static func describe(_ tech: String) -> String {
        switch tech {
        case CTRadioAccessTechnologyNR:     return "5G NR"
        case CTRadioAccessTechnologyNRNSA:  return "5G NSA"
        case CTRadioAccessTechnologyLTE:    return "LTE"
        case CTRadioAccessTechnologyWCDMA:  return "WCDMA"
        case CTRadioAccessTechnologyHSDPA:  return "HSDPA"
        case CTRadioAccessTechnologyHSUPA:  return "HSUPA"
        case CTRadioAccessTechnologyeHRPD:  return "eHRPD"
        case CTRadioAccessTechnologyGPRS:   return "GPRS"
        case CTRadioAccessTechnologyEdge:   return "EDGE"
        case CTRadioAccessTechnologyCDMA1x: return "CDMA 1x"
        default: return tech
        }
    }

    static func explain(_ tech: String) -> String {
        switch tech {
        case CTRadioAccessTechnologyNR:
            return "独立组网 5G，时延最低。信号弱时基站覆盖半径小于 LTE。"
        case CTRadioAccessTechnologyNRNSA:
            return "5G 锚定在 LTE 上，锚点信号弱时 5G 载波会被释放，反而不如纯 LTE 稳。"
        case CTRadioAccessTechnologyLTE:
            return "4G。覆盖最稳，时延中等。室内表现主要取决于频段。"
        case CTRadioAccessTechnologyHSDPA, CTRadioAccessTechnologyHSUPA, CTRadioAccessTechnologyWCDMA:
            return "3G。已退网或仅作语音兜底，数据体验会很差。"
        case CTRadioAccessTechnologyeHRPD, CTRadioAccessTechnologyCDMA1x,
             CTRadioAccessTechnologyEdge, CTRadioAccessTechnologyGPRS:
            return "2G。仅语音兜底，数据基本不可用。"
        default:
            return "未识别制式。"
        }
    }

    // MARK: - PLMN 运营商

    struct Carrier {
        let name: String
        /// 室内覆盖特征
        let indoorNote: String
        /// 主力低频段
        let lowBands: String
    }

    /// MCC+MNC → 运营商。
    /// 国内 5G 共建共享后，频段分配决定了室内覆盖差距，这是「同屋不同网」的根本原因。
    static func carrier(mcc: String, mnc: String) -> Carrier? {
        guard mcc == "460" else { return nil }
        switch mnc {
        case "00", "02", "07", "08", "20":
            return Carrier(
                name: "中国移动",
                indoorNote: "低频段最全（700MHz + 900MHz），室内穿透最好",
                lowBands: "Band 8 (900MHz) / Band 28 (700MHz)"
            )
        case "01", "06", "09":
            return Carrier(
                name: "中国联通",
                indoorNote: "低频有 900MHz，室内中等偏好",
                lowBands: "Band 8 (900MHz)"
            )
        case "03", "11":
            return Carrier(
                name: "中国电信",
                indoorNote: "低频仅 850MHz，室内穿透弱于移动；2100MHz 主力频段穿墙差",
                lowBands: "Band 5 (850MHz)"
            )
        case "15":
            return Carrier(
                name: "中国广电",
                indoorNote: "700MHz 覆盖好，与移动共建共享",
                lowBands: "Band 28 (700MHz)"
            )
        default:
            return nil
        }
    }

    /// 工程模式里显示的 PLMN（如 "460 11"）解析
    static func carrier(plmn: String) -> Carrier? {
        let parts = plmn.split(separator: " ").map(String.init)
        guard parts.count >= 2 else { return nil }
        return carrier(mcc: parts[0], mnc: parts[1])
    }

    // MARK: - 频段

    struct BandInfo {
        let band: Int
        let freq: String
        let duplex: String
        /// 室内穿透评级：1 最好，5 最差
        let penetration: Int
        let note: String
    }

    /// 3GPP 频段号 → 频率与穿透特性。
    /// 低频（<1GHz）绕射强、穿墙好；高频（>2GHz）容量大但穿墙差。
    static func band(_ n: Int) -> BandInfo? {
        switch n {
        case 1:  return BandInfo(band: 1,  freq: "2100MHz", duplex: "FDD", penetration: 4,
                                note: "容量大但穿墙差，室内边缘区常见")
        case 3:  return BandInfo(band: 3,  freq: "1800MHz", duplex: "FDD", penetration: 3,
                                note: "4G 主力覆盖，穿透中等")
        case 5:  return BandInfo(band: 5,  freq: "850MHz",  duplex: "FDD", penetration: 2,
                                note: "低频，穿墙好，电信室内覆盖主力")
        case 8:  return BandInfo(band: 8,  freq: "900MHz",  duplex: "FDD", penetration: 1,
                                note: "低频，穿墙最好，移动/联通室内主力")
        case 28: return BandInfo(band: 28, freq: "700MHz",  duplex: "FDD", penetration: 1,
                                note: "最低频，绕射最强，室内覆盖最优")
        case 34: return BandInfo(band: 34, freq: "2000MHz", duplex: "TDD", penetration: 4,
                                note: "移动 4G 补充频段，穿透一般")
        case 38: return BandInfo(band: 38, freq: "2600MHz", duplex: "TDD", penetration: 4,
                                note: "穿透较差")
        case 39: return BandInfo(band: 39, freq: "1900MHz", duplex: "TDD", penetration: 3,
                                note: "移动 4G 主力，穿透中等")
        case 40: return BandInfo(band: 40, freq: "2300MHz", duplex: "TDD", penetration: 4,
                                note: "穿透较差")
        case 41: return BandInfo(band: 41, freq: "2500MHz", duplex: "TDD", penetration: 4,
                                note: "移动 4G/5G 主力，容量大穿墙差")
        case 77: return BandInfo(band: 77, freq: "3300MHz", duplex: "TDD", penetration: 5,
                                note: "5G 中频，穿墙差")
        case 78: return BandInfo(band: 78, freq: "3500MHz", duplex: "TDD", penetration: 5,
                                note: "5G 主力频段，容量大但室内穿透最差")
        case 79: return BandInfo(band: 79, freq: "4900MHz", duplex: "TDD", penetration: 5,
                                note: "5G 高频，穿透最差，仅适合开阔或近点")
        default: return nil
        }
    }

    static func bandText(_ n: Int) -> String {
        guard let b = band(n) else { return "Band \(n)" }
        return "Band \(n) · \(b.freq) \(b.duplex)"
    }

    static func penetrationText(_ level: Int) -> String {
        switch level {
        case 1:  return "极好"
        case 2:  return "良好"
        case 3:  return "中等"
        case 4:  return "较差"
        default: return "极差"
        }
    }

    // MARK: - RSRP / RSRQ / SINR 判级

    static func rsrpGrade(_ v: Double) -> (text: String, level: Int) {
        if v >= -80  { return ("优秀", 0) }
        if v >= -95  { return ("良好", 1) }
        if v >= -105 { return ("一般", 2) }
        if v >= -115 { return ("较差", 3) }
        return ("极差", 4)
    }

    static func rsrqGrade(_ v: Double) -> (text: String, level: Int) {
        if v >= -10 { return ("良好", 0) }
        if v >= -13 { return ("一般", 1) }
        if v >= -16 { return ("较差", 2) }
        return ("极差", 3)
    }

    static func sinrGrade(_ v: Double) -> (text: String, level: Int) {
        if v >= 20 { return ("优秀", 0) }
        if v >= 13 { return ("良好", 1) }
        if v >= 0  { return ("一般", 2) }
        return ("较差", 3)
    }
}
