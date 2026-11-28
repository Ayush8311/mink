import AppKit
import MINKCore
import SwiftUI

/// MINK's colours as appearance-aware system colours, so they follow Light/Dark (and
/// the panel's forced appearance) without any view code checking the colour scheme.
enum Mink {
    private static func dynamic(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }

    /// MINK green, used where the user's accent is "Multicolor" (how native apps with their
    /// own accent behave). Any chosen system accent colour takes over everywhere.
    static let green = dynamic(NSColor(srgbRed: 0.29, green: 0.58, blue: 0.40, alpha: 1), NSColor(srgbRed: 0.40, green: 0.70, blue: 0.50, alpha: 1))

    /// Cards on the translucent panel: a light veil that keeps the material visible.
    /// Resolved per interface (glass veil in the panel, solid surface in the window).
    static let card = CardFill()
    static let cardHover = CardFill(hover: true)
    static let hairline = dynamic(NSColor(white: 0, alpha: 0.07), NSColor(white: 1, alpha: 0.08))
    static let track = dynamic(NSColor(white: 0, alpha: 0.07), NSColor(white: 1, alpha: 0.10))

    static let danger = Color(nsColor: .systemRed)

    static func priority(_ p: Priority) -> Color {
        switch p {
        case .high: Color(nsColor: .systemRed)
        case .medium: Color(nsColor: .systemOrange)
        case .low: Color(nsColor: .systemBlue)
        }
    }

    /// Reminders-style marks: "!", "!!", "!!!".
    static func priorityMark(_ p: Priority) -> String {
        switch p { case .low: "!"; case .medium: "!!"; case .high: "!!!" }
    }

    // MARK: Habit colours (ported palette rules)

    private static func rgb(_ hex: String) -> (Double, Double, Double) {
        let h = Array(HabitOptions.baseHex(hex).dropFirst())
        func c(_ i: Int) -> Double { Double(Int(String(h[i...i + 1]), radix: 16) ?? 0) / 255 }
        return (c(0), c(2), c(4))
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> NSColor {
        NSColor(srgbRed: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t, alpha: 1)
    }

    /// The habit's colour: its base in Light, lifted for contrast on dark glass.
    static func habit(_ value: String) -> Color {
        let base = rgb(value)
        return dynamic(mix(base, base, 0), mix((0.957, 0.953, 0.933), base, 0.70))
    }

    /// A soft tint of the habit's colour for icon wells.
    static func habitSoft(_ value: String) -> Color {
        let base = rgb(value)
        return dynamic(mix(base, (1, 1, 1), 0.82), mix((0.12, 0.13, 0.13), base, 0.32))
    }
}

/// Tracks macOS accent updates for both interfaces.
@MainActor @Observable
final class AccentWatcher {
    private(set) var tokens: AccentTokens = AccentWatcher.currentTokens()
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tokens = AccentWatcher.currentTokens()
            }
        }
    }

    func resolved(_ prefs: Preferences) -> AccentTokens {
        if prefs.followsSystemAccent { return tokens }
        return .derived(from: HabitPalette.of(prefs.accentHex).base)
    }

    static func currentTokens() -> AccentTokens { .system() }


}

// MARK: Building blocks

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Mink.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: AnyView?
    init(_ title: String, trailing: AnyView? = nil) { self.title = title; self.trailing = trailing }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).textCase(.uppercase).kerning(0.4)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }
}

/// Page title row: big title, small caption, optional trailing control.
struct PageHeader<Trailing: View>: View {
    let title: String
    var caption: String?
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                if let caption { Text(caption).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary) }
                Text(title).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 4)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, caption: String? = nil) { self.title = title; self.caption = caption; trailing = EmptyView() }
}

/// A round completion control with a drawn check (animates as a stroke, GPU-cheap).
struct CheckCircle: View {
    let done: Bool
    var tint: Color? = nil
    var size: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().strokeBorder(done ? AnyShapeStyle(fill) : AnyShapeStyle(.tertiary), lineWidth: 1.5)
            Circle().fill(fill).scaleEffect(done ? 1 : 0.4).opacity(done ? 1 : 0)
            CheckShape().trim(from: 0, to: done ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                .padding(size * 0.26)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.75), value: done)
        .contentShape(Circle())
    }

    private var fill: AnyShapeStyle { tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint) }
}

struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY - r.height * 0.1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
        return p
    }
}

/// A small icon well for a habit: its emoji, or its icon on a tint of its colour.
struct HabitBadge: View {
    let habit: Habit
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).fill(Mink.habitSoft(habit.color))
            if let e = habit.emoji {
                Text(e).font(.system(size: size * 0.55))
            } else {
                Image(systemName: HabitOptions.symbol(habit.icon)).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(Mink.habit(habit.color))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A thin progress ring.
struct Ring: View {
    let value: Double
    var size: CGFloat = 22
    var line: CGFloat = 3
    var body: some View {
        ZStack {
            Circle().stroke(Mink.track, lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, min(1, value))).stroke(.tint, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.4), value: value)
    }
}

/// Hover highlight for rows (cheap: one fill change, no shadows).
struct HoverRow: ViewModifier {
    @State private var hovering = false
    var radius: CGFloat = 10
    func body(content: Content) -> some View {
        content
            .background(hovering ? AnyShapeStyle(Mink.cardHover) : AnyShapeStyle(Color.clear), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverRow(radius: CGFloat = 10) -> some View { modifier(HoverRow(radius: radius)) }
}

/// A plain borderless icon button with a tooltip and an accessibility label.
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 13
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(hover ? AnyShapeStyle(Mink.cardHover) : AnyShapeStyle(Color.clear), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(label)
        .accessibilityLabel(label)
        .onHover { hover = $0 }
    }
}
