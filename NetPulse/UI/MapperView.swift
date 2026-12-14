import SwiftUI

/// 蜂窝信号实地测绘：带着手机走一圈，找出哪个位置信号最好
struct MapperView: View {
    let mapper: SignalMapper
    let cell: CellularMonitor

    @State private var label = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {

                    Card(title: "当前位置打点") {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("位置备注（可选，如「阳台」「书房」）", text: $label)
                                .font(.system(size: 14))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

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
                                let l = label
                                Task {
                                    await mapper.recordSpot(rat: cell.dataLine?.rat ?? "—", label: l)
                                    label = ""
                                }
                            } label: {
                                HStack {
                                    if mapper.isRecording {
                                        ProgressView().tint(.white)
                                        Text(mapper.progress.isEmpty ? "处理中" : mapper.progress)
                                    } else {
                                        Text("在此处打点")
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

                    Card(title: "怎么测") {
                        Text("在同一房间里换几个位置各打一个点，每个点会在蜂窝专线上连测 5 次。打完看下方排序，直接去分数最低的位置。位置差一两米，蜂窝信号可能差一个档。")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.sub)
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

                        if let mean = mapper.meanScore, mapper.spots.count >= 2 {
                            Card(title: "结论") {
                                VStack(alignment: .leading, spacing: 8) {
                                    if let best = mapper.best {
                                        Text("最好位置：\(best.label)")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(Theme.ink)
                                        Text("\(best.rat) · \(Int(best.avgMs))ms · 精度 ±\(Int(best.accuracy))m")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Theme.sub)
                                    }
                                    if let worst = mapper.worst, worst.id != mapper.best?.id {
                                        Divider().overlay(Theme.line)
                                        Text("最差位置：\(worst.label)")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                        Text("\(worst.rat) · \(Int(worst.avgMs))ms")
                                            .font(.system(size: 13))
                                            .foregroundStyle(Theme.sub)
                                    }
                                    Divider().overlay(Theme.line)
                                    KV(k: "平均质量分", v: "\(Int(mean))")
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
                Text("\(Int(spot.avgMs)) ms")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(rank == 1 ? Color(hex: 0x2E9E5B) : Theme.ink)
                    .monospacedDigit()
                Text("抖动 \(Int(spot.jitterMs)) · 丢包 \(Int(spot.lossRate * 100))%")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .monospacedDigit()
            }
        }
    }
}
