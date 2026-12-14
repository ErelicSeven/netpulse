import Foundation
import CoreTelephony

/// 蜂窝制式读取与排序。
/// 注意：公开 API 只给制式，不给 dBm / ASU / RSRP——
/// 信号强度数值在 iOS 上没有公开通道（需私有 API，App Store 会被拒）。
enum CellularInfo {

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

    /// 针对性说明：不同制式的问题性质完全不同
    static func explain(_ tech: String) -> String {
        switch tech {
        case CTRadioAccessTechnologyNR:
            return "独立组网 5G，时延最低。信号弱时基站覆盖半径小于 LTE。"
        case CTRadioAccessTechnologyNRNSA:
            return "5G 锚定在 LTE 上，锚点信号弱时 5G 载波会被释放，反而不如纯 LTE 稳。"
        case CTRadioAccessTechnologyLTE:
            return "4G。覆盖最稳，时延中等。若周围有 5G 却停在 LTE，说明 5G 覆盖不足或被关闭。"
        case CTRadioAccessTechnologyHSDPA, CTRadioAccessTechnologyHSUPA, CTRadioAccessTechnologyWCDMA:
            return "3G。已退网或仅作语音兜底，数据体验会很差。"
        case CTRadioAccessTechnologyeHRPD, CTRadioAccessTechnologyCDMA1x,
             CTRadioAccessTechnologyEdge, CTRadioAccessTechnologyGPRS:
            return "2G。仅语音兜底，数据基本不可用。"
        default:
            return "未识别制式。"
        }
    }
}
