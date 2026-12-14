import SwiftUI

/// 蜂窝信号实地测绘：带着手机走一圈，找出哪个位置信号最好
struct MapperView: View {
    let mapper: SignalMapper
    let cell: CellularMonitor

    @State private var label = ""
    @State private var mode = 0            // 0 = 录入读数（推荐），1 = 实测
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
                             ? "从「工程」页读出 RSRP / RSRQ / SINR 填进来。这是真实的空口信号，最准。"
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
                                ReadingField(title: "RSRP", unit: "dBm", text: $rsrpText, hint: "如 -98")
                                ReadingField(title: "RSRQ", unit: "dB", text: $rsrqText, hint: "如 -12")
                                ReadingField(title: "SINR", unit: "dB", text: $sinrText, hint: "如 15")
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

                    if !mapper.spots.isEmpty {
                        Card(title: "点位 · 按质量排序") {
                            VStack(spacing: 0) {
                                ForEach(Array(mapper.spots.enumerated()), id: \.element.id) { idx, s in
                                    if idx > 0 { Divider().overlay(Theme.line).padding(.vertical, 10) }
                                    SpotRow(spot: s, rank: idx + 1)
                                }
                            }
                        }

                        if mapper.spots.count >= 2,
                           let best = mapper.best, let worst = mapper.worst,
                           best.id != worst.id {
                            Card(title: "结论") {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("最好位置：\(best.label)")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.ink)
                                    Text("\(best.rat) · \(best.summary)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.sub)
                                    Divider().overlay(Theme.line)
                                    Text("最差位置：\(worst.label)")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Text("\(worst.rat) · \(worst.summary)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.sub)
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
        Task {
            if mode == 0 {
                await mapper.recordManual(
                    rat: rat, label: l,
                    rsrp: Double(rsrpText.trimmingCharacters(in: .whitespaces)),
                    rsrq: Double(rsrqText.trimmingCharacters(in: .whitespaces)),
                    sinr: Double(sinrText.trimmingCharacters(in: .whitespaces))
                )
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
                Text("\(spot.rat) · \(spot.coordText)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .monospacedDigit()
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(spot.hasRadio ? "真实信号" : "实测")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(rank == 1 ? Color(hex: 0x2E9E5B) : Theme.sub)
                Text(spot.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}
