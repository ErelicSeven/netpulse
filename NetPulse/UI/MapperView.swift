import SwiftUI

/// 蜂窝信号实地测绘：带着手机走一圈，找出哪个位置、哪张卡信号最好
struct MapperView: View {
    let mapper: SignalMapper
    let cell: CellularMonitor

    @State private var label = ""
    @State private var mode = 0            // 0 = 录入读数（推荐），1 = 实测
    @State private var plmnText = ""
    @State private var bandText = ""
    @State private var rsrpText = ""
    @State private var rsrqText = ""
    @State private var sinrText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {

                    Card(title: "打点方式") {
                        Picker("", selection: $mode) {
                            Text("录入读数").tag(0)
                            Text("实测时延").tag(1)
                        }
                        .pickerStyle(.segmented)

                        Text(mode == 0
                             ? "从「工程」页读出 PLMN、频段、RSRP / RSRQ / SINR 填进来。真实空口信号，最准。"
                             : "App 在蜂窝专线上连测 5 次，取时延与丢包。间接反映信号，且依赖强制蜂窝是否可用。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }

                    Card(title: mode == 0 ? "录入工程模式读数" : "当前位置实测") {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("位置备注（如「阳台」「书房」）", text: $label)
                                .font(.system(size: 14))
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            if mode == 0 {
                                ReadingField(title: "PLMN", unit: "", text: $plmnText, hint: "如 460 11")
                                ReadingField(title: "频段", unit: "", text: $bandText, hint: "如 1")
                                ReadingField(title: "RSRP", unit: "dBm", text: $rsrpText, hint: "如 -105")
                                ReadingField(title: "RSRQ", unit: "dB", text: $rsrqText, hint: "如 -13")
                                ReadingField(title: "SINR", unit: "dB", text: $sinrText, hint: "如 14.4")

                                if let c = CellularInfo.carrier(plmn: plmnText.trimmingCharacters(in: .whitespaces)) {
                                    Text("识别为 \(c.name)：\(c.indoorNote)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.sub)
                                }
                                if let n = Int(bandText.trimmingCharacters(in: .whitespaces)),
                                   let b = CellularInfo.band(n) {
                                    Text("Band \(n) · \(b.freq) \(b.duplex)，穿透\(CellularInfo.penetrationText(b.penetration))。\(b.note)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.sub)
                                }
                            }

                            if !mapper.canRecord {
                                Button {
                                    mapper.requestPermission()
                                } label: {
                                    Text("授权位置权限")
                                        .font(.system(size: 14, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Theme.line, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .foregroundStyle(Theme.ink)
                                }
                            }

                            Button {
                                submit()
                            } label: {
                                HStack {
                                    if mapper.isRecording {
                                        ProgressView().tint(.white)
                                        Text(mapper.progress.isEmpty ? "处理中" : mapper.progress)
                                    } else {
                                        Text(mode == 0 ? "录入并打点" : "在此处实测")
                                    }
                                }
                                .font(.system(size: 15, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .disabled(mapper.isRecording || !mapper.canRecord)

                            if let err = mapper.lastError {
                                Text(err)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }

                    // 跨运营商对比
                    if !mapper.carrierRows.isEmpty {
                        Card(title: "运营商对比") {
                            VStack(spacing: 0) {
                                ForEach(Array(mapper.carrierRows.enumerated()), id: \.element.id) { idx, r in
                                    if idx > 0 { Divider().overlay(Theme.line).padding(.vertical, 10) }
                                    CarrierRowView(row: r, isBest: idx == 0)
                                }
                            }
                            if let gap = mapper.carrierGap {
                                Divider().overlay(Theme.line).padding(.vertical, 10)
                                Text("\(gap.better.carrier) 比 \(gap.worse.carrier) 强 \(Int(gap.worse.bestRsrp! - gap.better.bestRsrp!))dB。"
                                     + "这超出手机硬件差异，更可能是覆盖或频段差别。换数据卡比换手机有用。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }

                    if !mapper.spots.isEmpty {
                        Card(title: "点位 · 按质量排序") {
                            VStack(spacing: 0) {
                                ForEach(Array(mapper.spots.enumerated()), id: \.element.id) { idx, s in
                                    if idx > 0 { Divider().overlay(Theme.line).padding(.vertical, 10) }
                                    SpotRow(spot: s, rank: idx + 1)
                                }
                            }
                        }

                        Button {
                            mapper.clear()
                        } label: {
                            Text("清空点位")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.sub)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("测绘")
        }
    }

    private func submit() {
        let l = label
        let rat = cell.dataLine?.rat ?? "—"
        let plmn = plmnText.trimmingCharacters(in: .whitespaces)
        let band = Int(bandText.trimmingCharacters(in: .whitespaces))
        Task {
            if mode == 0 {
                await mapper.recordManual(
                    rat: rat, label: l, plmn: plmn, band: band,
                    rsrp: Double(rsrpText.trimmingCharacters(in: .whitespaces)),
                    rsrq: Double(rsrqText.trimmingCharacters(in: .whitespaces)),
                    sinr: Double(sinrText.trimmingCharacters(in: .whitespaces))
                )
                plmnText = ""; bandText = ""
                rsrpText = ""; rsrqText = ""; sinrText = ""
            } else {
                await mapper.recordMeasured(rat: rat, label: l)
            }
            label = ""
        }
    }
}

private struct ReadingField: View {
    let title: String
    let unit: String
    @Binding var text: String
    let hint: String

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 50, alignment: .leading)
            TextField(hint, text: $text)
                .font(.system(size: 15))
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(unit)
                .font(.system(size: 13))
                .foregroundStyle(Theme.sub)
                .frame(width: 34, alignment: .leading)
        }
    }
}

private struct CarrierRowView: View {
    let row: SignalMapper.CarrierRow
    let isBest: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.carrier)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text("\(row.count) 个点" + (row.bestBand.map { " · \(CellularInfo.bandText($0))" } ?? ""))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
            if let r = row.bestRsrp {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(Int(r)) dBm")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isBest ? Color(hex: 0x2E9E5B) : Theme.accent)
                        .monospacedDigit()
                    Text(CellularInfo.rsrpGrade(r).text)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                }
            }
        }
    }
}

private struct SpotRow: View {
    let spot: SignalMapper.Spot
    let rank: Int

    private var gradeColor: Color {
        switch spot.grade {
        case "优": return Color(hex: 0x2E9E5B)
        case "良": return Theme.ink
        default:   return Theme.accent
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(spot.grade)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 34, height: 26)
                .background(gradeColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .foregroundStyle(gradeColor)

            VStack(alignment: .leading, spacing: 3) {
                Text(spot.label)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(spot.radioLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(spot.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                Text(spot.coordText)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.sub)
                    .monospacedDigit()
            }
        }
    }
}
