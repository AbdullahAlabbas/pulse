import SwiftUI
import AppKit

enum Theme {
    /// Brand terracotta from the mascot, with separate light and dark steps so both keep 3:1 contrast.
    static let accent = dynamic(light: 0xB4513F, dark: 0xD06A55)
    static let warning = Color(hex: 0xFAB219)
    static let critical = Color(hex: 0xD03B3B)
    static let good = Color(hex: 0x0CA30C)

    static let cardFill = Color.primary.opacity(0.055)
    static let cardRadius: CGFloat = 12

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

struct Caption: View {
    let text: String
    var color: Color? = nil
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon) }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 11))
        .foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
    }
}

// MARK: - Motion

extension EnvironmentValues {
    /// True when the view is rendered to an image (README screenshots), so one-time entrance animations show their end state.
    @Entry var isStaticRender = false
}

/// Numbers roll to their new value instead of jumping. Turned off when Reduce Motion is on.
private struct RollingNumber<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: value)
    }
}

extension View {
    func rollingNumber(_ value: some Equatable) -> some View {
        modifier(RollingNumber(value: value))
    }
}

// MARK: - Containers

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

// MARK: - Charts

/// A single-series trend line with a soft area fill. Hovering shows the value under the pointer.
struct Sparkline: View {
    let values: [Double]
    var maxValue: Double? = nil
    var format: (Double) -> String = Format.percent
    @State private var hoverIndex: Int?

    var body: some View {
        GeometryReader { geo in
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let points = values.enumerated().map { i, v in
                CGPoint(x: values.count > 1 ? geo.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0,
                        y: 1 + (geo.size.height - 2) * (1 - CGFloat(min(v / top, 1))))
            }
            ZStack(alignment: .topLeading) {
                if points.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: points[0].x, y: geo.size.height))
                        points.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: points[points.count - 1].x, y: geo.size.height))
                    }
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.14), Theme.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(points) }
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                if let i = hoverIndex, i < points.count {
                    Rectangle().fill(Color.primary.opacity(0.25)).frame(width: 1, height: geo.size.height).offset(x: points[i].x)
                    Text(format(values[i]))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.regularMaterial, in: Capsule())
                        .fixedSize()
                        .offset(x: min(max(points[i].x - 16, 0), geo.size.width - 34), y: -16)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let location) = phase, values.count > 1 {
                    hoverIndex = Int((location.x / geo.size.width * CGFloat(values.count - 1)).rounded())
                } else {
                    hoverIndex = nil
                }
            }
        }
    }
}

/// A slim bar for a ratio against a limit. The track is a light step of the fill's color.
struct Meter: View {
    let fraction: Double
    var color: Color = Theme.accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                Capsule().fill(color).frame(width: fraction > 0 ? max(geo.size.width * min(fraction, 1), 5) : 0)
            }
        }
        .frame(height: 5)
    }
}

/// How much of a quota is left, with a tick where it would be at an even pace.
/// Fill past the tick means usage is behind pace (quota in reserve).
struct UsageBar: View {
    let left: Double
    var paceLeft: Double? = nil
    var color: Color = Theme.accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Meter(fraction: left, color: color)
                if let paceLeft {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.primary.opacity(0.75))
                        .frame(width: 2, height: 11)
                        .offset(x: min(max(geo.size.width * paceLeft - 1, 0), geo.size.width - 2))
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 11)
    }
}

/// Cost per day as columns, with the first date, a caption and "Today" underneath. Today is drawn in the full
/// accent and earlier days in a lighter step. Hovering a column puts that day's cost in the caption.
struct DailyBars: View {
    let days: [DailyCost]
    var caption = "Cost per day at API prices"
    /// When set, the caption gets a chevron and toggles something below the chart.
    var isExpanded: Binding<Bool>? = nil
    @State private var hoverIndex: Int?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isStaticRender) private var isStaticRender

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let gap: CGFloat = 2
                let width = max((geo.size.width - gap * CGFloat(days.count - 1)) / CGFloat(max(days.count, 1)), 1)
                let top = max(days.map(\.cost).max() ?? 0, 0.0001)
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                        UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                            .fill(color(i, cost: day.cost))
                            .frame(width: width, height: day.cost > 0 ? max(geo.size.height * day.cost / top, 3) : 1)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
                .scaleEffect(x: 1, y: grown || reduceMotion || isStaticRender ? 1 : 0, anchor: .bottom) // bars rise once when shown
                .onAppear { withAnimation(.easeOut(duration: 0.45)) { grown = true } }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let location) = phase {
                        hoverIndex = min(max(Int(location.x / (width + gap)), 0), days.count - 1)
                    } else {
                        hoverIndex = nil
                    }
                }
            }
            .frame(height: 34)

            HStack {
                Text(days.first.map { $0.day.formatted(.dateTime.month(.abbreviated).day()) } ?? "")
                Spacer()
                if let isExpanded {
                    Button { withAnimation(.easeOut(duration: 0.15)) { isExpanded.wrappedValue.toggle() } } label: {
                        HStack(spacing: 3) {
                            Text(centerText)
                            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                                .rotationEffect(.degrees(isExpanded.wrappedValue ? 180 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isExpanded.wrappedValue ? "Hide cost by model" : "Show cost by model")
                } else {
                    Text(centerText)
                }
                Spacer()
                Text("Today")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
    }

    private var centerText: String {
        guard let i = hoverIndex, days.indices.contains(i) else { return caption }
        let day = days[i]
        return "\(day.day.formatted(.dateTime.month(.abbreviated).day())) · \(Format.money(day.cost)) · \(Format.tokens(day.tokens))"
    }

    private func color(_ i: Int, cost: Double) -> Color {
        if cost == 0 { return Color.primary.opacity(0.12) }
        return i == hoverIndex || i == days.count - 1 ? Theme.accent : Theme.accent.opacity(0.5)
    }
}

/// A battery outline filled to the charge level, like the one in the macOS menu bar.
struct BatteryIcon: View {
    let fraction: Double
    let color: Color
    var isCharging = false

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.secondary, lineWidth: 1.5)
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color)
                        .frame(width: max((geo.size.width) * min(max(fraction, 0), 1), 3))
                }
                .padding(3)
                if isCharging {
                    Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white).shadow(radius: 1).frame(maxWidth: .infinity)
                }
            }
            .frame(width: 44, height: 22)
            RoundedRectangle(cornerRadius: 1).fill(Color.secondary).frame(width: 2.5, height: 8)
        }
    }
}

// MARK: - Controls

/// A round Control Center style button with its name underneath. It fills with the accent color when on.
struct RoundControl: View {
    let icon: String
    let title: String
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .symbolEffect(.bounce, value: isOn) // skipped automatically when Reduce Motion is on
                    .foregroundStyle(isOn ? Color.white : Color.primary)
                    .frame(width: 40, height: 40)
                    .background(isOn ? Theme.accent : Color.primary.opacity(hovering ? 0.16 : 0.1), in: Circle())
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

/// Switch for the panel's tabs. One highlight slides between the options instead of each option drawing its own,
/// so switching doesn't blink.
struct TabSwitch: View {
    let options: [String]
    @Binding var selection: Int
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, title in
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selection == i ? Color.primary : Color.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background {
                        if selection == i {
                            Capsule().fill(Color.primary.opacity(0.12)).matchedGeometryEffect(id: "highlight", in: highlight)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) { selection = i }
                    }
            }
        }
        .padding(2)
        .background(Theme.cardFill, in: Capsule())
    }
}

/// A small label/value pair.
struct Metric: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A slim slider with a capsule track and a round knob that grows on hover.
struct PillSlider: View {
    @Binding var value: Float
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let knob: CGFloat = hovering || dragging ? 14 : 12
            let x = CGFloat(value) * (geo.size.width - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(height: 4)
                Capsule().fill(Theme.accent).frame(width: x + knob / 2, height: 4)
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .frame(width: knob, height: knob)
                    .offset(x: x)
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    dragging = true
                    value = Float(min(max((gesture.location.x - knob / 2) / (geo.size.width - knob), 0), 1))
                }
                .onEnded { _ in dragging = false })
        }
        .frame(height: 16)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
