import SwiftUI

struct Card<Content: View>: View {
    let title: String?
    let symbol: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, symbol: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Label(title, systemImage: symbol ?? "circle")
                    .font(.headline)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.primary)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.5)))
    }
}

struct Badge: View {
    let text: String
    var color: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct Bullets: View {
    let items: [String]
    var symbol = "circle.fill"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { s in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: symbol).font(.system(size: 5)).foregroundStyle(.secondary)
                    Text(s).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

extension Viability {
    var swiftColor: Color {
        switch self { case .good: .green; case .declining: .yellow; case .test: .orange; case .poor: .red }
    }
}

enum SunColor {
    /// Blue (shade) → green → yellow → orange (full sun).
    static func color(hours: Double) -> Color {
        let t = min(max(hours / 10, 0), 1)
        return Color(hue: 0.62 - 0.54 * t, saturation: 0.85, brightness: 0.95)
    }
}

struct EmptyHint: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
    }
}

extension Double {
    var inches: String { String(format: "%.2f\"", self) }
    var oneDecimal: String { String(format: "%.1f", self) }
}
