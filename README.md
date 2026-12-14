# NetPulse · 蜂窝网络延迟与信号优化

针对 iPhone 17 Pro / iOS 26.7 的蜂窝流量优化工具。

## 先说清楚边界

**"用 iOS 26.7 的漏洞优化信号"这条路径不存在。**

- iOS 26.7 本身是安全维护版，修掉了 80+ 个 CVE（含"恶意 App 可取得 root 权限"的高危项）。这些洞在 26.7 上是封堵状态，不是可用入口。
- LiveContainer 是侧载容器，只提供 App 运行环境与 JIT，不给 root、不给内核态、触达不到基带。iPhone 17 Pro 的射频由独立 baseband 固件管理，App 沙盒够不到。
- 任何宣称能"改射频参数提升信号"的 iOS App，本质上都是在改不了的东西上做包装。

**所以本工具做的是能真正落地的那部分**：测量、定位问题、给出可执行动作。

## 五个功能

### 1. 蜂窝态势
- 当前制式（5G NR / 5G NSA / LTE / 3G / 2G），NSA 单独标记
- 制式回落检测：10 分钟内回落次数 + 完整变化历史
- 蜂窝链路层质量（iOS 26 新增的 `NWPath.linkQuality`，单独订阅蜂窝路径）
- 低数据模式 / 超低数据模式 / IPv6 支持
- 机身热状态（热降频会直接压低调制解调器速率）
- 双卡信息：运营商、MCC/MNC、哪张是数据卡

### 2. 链路探测
- **强制走蜂窝**（`NWParameters.requiredInterfaceType = .cellular`），这是把 Wi-Fi 排除在外、测到流量链路本身的唯一可靠手段
- 三种探测方式：TCP 握手 / TLS 握手 / QUIC 1-RTT
- 12 个目标并发探测，实时回填
- 统计均值、抖动、丢包率、综合评分
- 链路校验：如果指定了"仅蜂窝"但样本多数走了 Wi-Fi，会明确告知这轮数据无效

### 3. 信号测绘
同一个房间里，位置差一两米蜂窝信号可能差一个档。
- 在当前位置打点：取 GPS 定位 → 蜂窝专线上连测 5 次 → 记录制式、时延、抖动、丢包
- 按质量排序，直接告诉你站哪儿信号最好
- 位置数据仅存本机，不上传

### 4. DNS 竞速 + 一键下发
- 5 个 DoH 端点并发测速 + 系统解析基线对比
- 运营商 DNS 在蜂窝下经常被劫持、限速或返回跨省节点，解析本身就可能吃掉 100ms+
- 通过 `NEDNSSettingsManager` 下发系统级 DoH 配置，这是本工具唯一真正改动系统网络行为的通道

### 5. 建议
全部基于实测数据生成，每条都带具体设置路径。没数据就不给建议。

## iOS 不提供的东西

| 想要 | 实际情况 |
|---|---|
| 蜂窝信号强度 dBm / RSRP | 无公开 API。`CTSignalStrength` 是私有 API，App Store 会拒 |
| 基站 ID、频段、载波聚合 | 无公开 API |
| 周边 Wi-Fi 列表扫描 | 需 Hotspot Helper 能力，常规应用拿不到 |
| 修改射频 / 基带参数 | 沙盒无法触达 |

信号质量改用可测指标替代：制式稳定性 + 蜂窝专线实测时延/抖动/丢包 + 链路层质量 + 热降频。

## 依赖的 API 版本

- `NWPath.linkQuality` / `isUltraConstrained` / `unsatisfiedReason` — **iOS 26.0+**（有 availability 兜底，低版本自动退化）
- `NEHotspotNetwork.fetchCurrent()` — iOS 13+，iOS 26 SDK 下 `CNCopyCurrentNetworkInfo` 已失效
- `NEDNSSettingsManager` — iOS 14+
- 部署目标 iOS 17.0

## 构建

本机是 Windows，无法编译 iOS。用 GitHub Actions 出包：

```bash
# 1. 推到 GitHub 仓库
# 2. Actions → Build IPA → Run workflow
# 3. 下载产物 NetPulse-unsigned.ipa
```

本地有 Mac 的话：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project NetPulse.xcodeproj -scheme NetPulse \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

## 安装到 LiveContainer

未签名 IPA 需要先签名，用 SideStore / AltStore 签名后导入 LiveContainer。

**纯 Swift + SwiftUI，无动态代码，不需要 JIT。**

## 功能受限说明

| 功能 | LiveContainer 内 | 正常侧载（付费账号） |
|---|---|---|
| 制式 / 回落 / 热状态 | 可用 | 可用 |
| 蜂窝链路质量 | 可用 | 可用 |
| 链路探测 / 测绘 | 可用 | 可用 |
| DNS 竞速 | 可用 | 可用 |
| DoH 下发 | 受限 | 可用 |

`dns-settings` 属于 Network Extensions entitlement，免费开发者账号的 Provisioning Profile 里没有这一项，签名时会被剥离。LiveContainer 的宿主 entitlement 也通常不含此项。所以 DoH 下发在免费签名 / LiveContainer 环境下大概率失败——探测与测绘不受影响。

## 结构

```
NetPulse/
├── Core/
│   ├── Models.swift              数据模型、探测目标、DoH 端点
│   ├── LatencyProbe.swift        NWConnection 握手计时，支持指定物理接口
│   ├── NodeScanner.swift         并发链路扫描与统计
│   ├── CellularMonitor.swift     制式、双卡、回落、热状态、蜂窝数据权限
│   ├── CellularPathMonitor.swift 只订阅蜂窝路径的 NWPath
│   ├── SignalMapper.swift        位置标记的蜂窝信号测绘
│   ├── DNSRacer.swift            DoH 并发测速 + 系统解析基线
│   ├── DNSViewModel.swift        竞速编排
│   ├── DNSProfileApplier.swift   系统级 DoH 配置下发
│   └── RouteAdvisor.swift        实测数据 → 可执行建议
└── UI/
    ├── Theme.swift               极简配色
    ├── RootView.swift
    ├── CellularView.swift        蜂窝态势
    ├── ProbeView.swift           链路探测
    ├── MapperView.swift          信号测绘
    ├── DNSView.swift             DNS 竞速
    └── AdviceView.swift          建议
```

## 注意事项

- 探测会产生少量蜂窝流量，12 目标 × 3 轮 × 握手，约几百 KB
- 测绘每次打点约 5 次蜂窝握手
- 机身过热时调制解调器会降频，测量值偏悲观，建议降温后重测
