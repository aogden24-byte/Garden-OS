import SwiftUI
import AppKit

/// Shared spacing and shape values so every screen lines up the same way.
enum Theme {
    static let corner: CGFloat = 14
    static let pagePadding: CGFloat = 24
    static let gap: CGFloat = 16
    static let readingWidth: CGFloat = 1180
    static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: corner, style: .continuous) }
}

struct Card<Content: View>: View {
    let title: String?
    let symbol: String?
    var tint: Color
    @ViewBuilder var content: Content

    init(_ title: String? = nil, symbol: String? = nil, tint: Color = .accentColor, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 7) {
                    if let symbol {
                        Image(systemName: symbol).foregroundStyle(tint).imageScale(.medium).frame(width: 20)
                            .accessibilityHidden(true)
                    }
                    Text(title).font(.headline)
                }
                .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: Theme.shape)
        .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
    }
}

/// A scrolling page with consistent margins and a comfortable maximum width.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gap) { content }
                .padding(Theme.pagePadding)
                .frame(maxWidth: Theme.readingWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Large title with an optional one-line explanation, used at the top of a page.
struct PageHeader<Accessory: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: Accessory

    init(_ title: String, subtitle: String? = nil, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                if let subtitle { Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 12)
            accessory
        }
    }
}

/// One headline number with a label above and a short note below.
struct StatTile: View {
    let title: String
    let value: String
    var caption: String = ""
    var symbol: String?
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).foregroundStyle(tint == .primary ? Color.secondary : tint).accessibilityHidden(true) }
                Text(title)
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            .frame(height: 18)
            Text(value)
                .font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            if !caption.isEmpty {
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background(.fill.quaternary, in: Theme.shape)
        .overlay(Theme.shape.strokeBorder(.separator.opacity(0.35), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}

struct Badge: View {
    let text: String
    var color: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}

struct Bullets: View {
    let items: [String]
    var symbol = "circle.fill"
    /// Color for the marker only; the words stay in the normal text color so they're easy to read.
    var tint: Color?

    /// Splits "12. Do this" into ("12.", "Do this"); nil for anything that doesn't start with a number and a full stop.
    static func numbered(_ s: String) -> (number: String, rest: String)? {
        let digits = s.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2, s.dropFirst(digits.count).hasPrefix(". ") else { return nil }
        return (digits + ".", String(s.dropFirst(digits.count + 2)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { s in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let step = Self.numbered(s) {
                        // "1. Do this" is a numbered step: the number is the marker, so no dot as well.
                        Text(step.number).monospacedDigit().foregroundStyle(.secondary)
                        Text(step.rest).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Image(systemName: symbol).font(.system(size: symbol == "circle.fill" ? 5 : 11)).foregroundStyle(tint ?? Color.secondary)
                            .accessibilityHidden(true)
                        Text(s).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

/// "Go to another screen" link, used at the bottom of summary cards.
struct LinkButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).accessibilityHidden(true)
            }
        }
        .buttonStyle(.link)
    }
}

/// The row of second-level tabs that sits under the toolbar.
struct ScopeBar<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String

    var body: some View {
        Picker("Section", selection: $selection) {
            ForEach(items, id: \.self) { Text(title($0)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        // A fresh control for each set of tabs; a reused one can keep the last set's width and cut names short.
        .id(items)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

extension View {
    /// Translucent panel that floats over the map.
    func floatingPanel() -> some View {
        background(.thickMaterial, in: Theme.shape)
            .overlay(Theme.shape.strokeBorder(.separator.opacity(0.4), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    }

    /// Asks before deleting something that can't be brought back.
    func confirmDelete(_ title: String, message: String, isPresented: Binding<Bool>, action: @escaping () -> Void) -> some View {
        confirmationDialog(title, isPresented: isPresented) {
            Button("Delete", role: .destructive, action: action)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

extension Viability {
    var swiftColor: Color {
        switch self { case .good: .green; case .declining: .amber; case .test: .orange; case .poor: .red }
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

extension BedWaterStatus.Action {
    var symbol: String {
        switch self {
        case .waterNow: "drop.fill"
        case .waterSoon: "drop.halffull"
        case .rainExpected: "cloud.rain.fill"
        case .ok: "checkmark.circle.fill"
        case .noCrops: "circle.dashed"
        }
    }
    var color: Color {
        switch self {
        case .waterNow: .red
        case .waterSoon: .orange
        case .rainExpected: .blue
        case .ok: .green
        case .noCrops: .secondary
        }
    }
}

/// List on the left, details on the right, with the same proportions on every screen.
struct SplitPage<Master: View, Detail: View>: View {
    @ViewBuilder var master: Master
    @ViewBuilder var detail: Detail

    var body: some View {
        HSplitView {
            master.frame(minWidth: 230, idealWidth: 270, maxWidth: 340, maxHeight: .infinity)
            detail.frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Two-line row for the left-hand lists.
struct ListRow<Accessory: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var accessory: Accessory

    init(_ title: String, subtitle: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            accessory
        }
        .padding(.vertical, 3)
    }
}

extension View {
    /// Grouped settings-style form that stays a comfortable width in a wide window.
    func detailForm() -> some View {
        formStyle(.grouped).frame(maxWidth: 820).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A number box that takes what you type as you type it. The built-in number field only keeps a value
/// after Return or Tab, so a number typed just before clicking a button was silently dropped.
struct NumberField: View {
    private let title: String
    private let value: Binding<Double?>
    private let range: ClosedRange<Double>
    private let decimals: Int
    private let prompt: String?
    @State private var text = ""
    @FocusState private var focused: Bool

    /// A number that always has a value. Clearing the box leaves the last good number in place.
    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double> = 0...1_000_000, decimals: Int = 2, prompt: String? = nil) {
        self.title = title
        self.value = Binding<Double?>(get: { value.wrappedValue }, set: { if let v = $0 { value.wrappedValue = v } })
        self.range = range; self.decimals = decimals; self.prompt = prompt
    }

    /// A whole number, such as a count of plants.
    init(_ title: String, count: Binding<Int>, in range: ClosedRange<Int>, prompt: String? = nil) {
        self.title = title
        self.value = Binding<Double?>(get: { Double(count.wrappedValue) }, set: { if let v = $0 { count.wrappedValue = Int(v.rounded()) } })
        self.range = Double(range.lowerBound)...Double(range.upperBound); self.decimals = 0; self.prompt = prompt
    }

    /// A number that may be left blank.
    init(_ title: String, optional value: Binding<Double?>, in range: ClosedRange<Double> = 0...1_000_000, decimals: Int = 2, prompt: String? = nil) {
        self.title = title
        self.value = value
        self.range = range; self.decimals = decimals; self.prompt = prompt
    }

    var body: some View {
        TextField(title, text: $text, prompt: prompt.map { Text($0) })
            .focused($focused)
            .onAppear { text = shown(value.wrappedValue) }
            .onChange(of: text) { _, typed in
                guard focused else { return }
                let cleaned = typed.filter { !" $,%".contains($0) }
                if cleaned.isEmpty { value.wrappedValue = nil }
                else if let v = Double(cleaned), v.isFinite { value.wrappedValue = min(max(v, range.lowerBound), range.upperBound) }
            }
            .onChange(of: focused) { _, on in if !on { text = shown(value.wrappedValue) } }
            .onChange(of: value.wrappedValue) { _, v in if !focused || v == nil { text = shown(v) } }
    }

    private func shown(_ v: Double?) -> String {
        guard let v else { return "" }
        return v.formatted(.number.precision(.fractionLength(0...decimals)).grouping(.never).locale(Locale(identifier: "en_US")))
    }
}

/// A short note set apart from the page: a tip, a warning or "why this matters".
/// A weather symbol that stays visible in Light Mode, where the system's own multicolor clouds are white on white.
struct WeatherIcon: View {
    let symbol: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .dark {
            Image(systemName: symbol).symbolRenderingMode(.multicolor)
        } else if symbol.hasPrefix("sun") {
            Image(systemName: symbol).foregroundStyle(.orange)
        } else {
            Image(systemName: symbol).symbolRenderingMode(.palette)
                .foregroundStyle(Color.gray, symbol.contains("sun") ? Color.orange : symbol.contains("bolt") ? Color.yellow : Color.blue)
        }
    }
}

struct Callout: View {
    let text: String
    var symbol = "info.circle.fill"
    var tint: Color = .accentColor

    init(_ text: String, symbol: String = "info.circle.fill", tint: Color = .accentColor) {
        self.text = text; self.symbol = symbol; self.tint = tint
    }

    var body: some View {
        Label { Text(LocalizedStringKey(text)).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// A line of text to paste somewhere else, with a Copy button.
struct CopyableLine: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack {
            Text(text).font(.system(.callout, design: .monospaced)).textSelection(.enabled).lineLimit(2)
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

extension Color {
    /// A yellow that stays readable as text on a white background (plain yellow doesn't).
    static let amber = Color(nsColor: NSColor(name: nil) { look in
        look.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]) != nil
            ? .systemYellow : NSColor(red: 0.60, green: 0.42, blue: 0.0, alpha: 1)
    })
}
