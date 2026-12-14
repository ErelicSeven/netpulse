import SwiftUI

/// 极简未来主义 × Dieter Rams：主背景 #F5F5F5、文字 #1D1D1F、强调色 #FF5C1A 仅用于关键数据
enum Theme {
    static let bg = Color(hex: 0xF5F5F5)
    static let ink = Color(hex: 0x1D1D1F)
    static let sub = Color(hex: 0x6E6E73)
    static let line = Color(hex: 0xE3E3E6)
    static let accent = Color(hex: 0xFF5C1A)
    static let card = Color.white
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension Recommendation.Level {
    var color: Color {
        switch self {
        case .critical: return Theme.accent
        case .warn:     return Color(hex: 0xF5A623)
        case .good:     return Color(hex: 0x2E9E5B)
        case .info:     return Theme.sub
        }
    }

    var tag: String {
        switch self {
        case .critical: return "严重"
        case .warn:     return "注意"
        case .good:     return "良好"
        case .info:     return "提示"
        }
    }
}

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .tracking(1.5)
                .foregroundStyle(Theme.sub)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct KV: View {
    let k: String
    let v: String
    var highlight = false

    var body: some View {
        HStack {
            Text(k).font(.system(size: 14)).foregroundStyle(Theme.sub)
            Spacer()
            Text(v)
                .font(.system(size: 14, weight: highlight ? .semibold : .regular))
                .foregroundStyle(highlight ? Theme.accent : Theme.ink)
                .monospacedDigit()
        }
    }
}

struct Metric: View {
    let value: String
    let unit: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
            }
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
