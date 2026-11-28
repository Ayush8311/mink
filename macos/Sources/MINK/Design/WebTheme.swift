import AppKit
import MINKCore
import SwiftUI

/// The website's design tokens (`src/styles/tokens.css`), light and dark, used by the
/// full application window. The panel keeps its glass look.
enum W {
    static func dyn(_ light: UInt32, _ dark: UInt32, _ la: CGFloat = 1, _ da: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .hex(dark, da) : .hex(light, la)
        })
    }

    static let bg = dyn(0xF6F5F1, 0x161816)
    static let surface = dyn(0xFFFFFF, 0x1F2220)
    static let surfaceMuted = dyn(0xFAF9F6, 0x1B1D1B)
    static let fill = dyn(0xF0EFEA, 0x2A2D2A)
    static let fillStrong = dyn(0xE6E5DF, 0x343834)
    static let weekend = dyn(0x1D1D1F, 0xFFFFFF, 0.022, 0.025)
    static let text = dyn(0x1D1D1F, 0xECEBE6)
    static let text2 = dyn(0x6E6E73, 0xA3A6A0)
    static let text3 = dyn(0xA1A1A6, 0x7D817A)
    static let border = dyn(0x1D1D1F, 0xFFFFFF, 0.08, 0.075)
    static let borderStrong = dyn(0x1D1D1F, 0xFFFFFF, 0.14, 0.13)
    static let scrimEdge = dyn(0x1D1D1F, 0x000000, 0.06, 0.3)
    static let warm = dyn(0xC0843A, 0xD29A52)
    static let warmSoft = dyn(0xF6EEE3, 0x3A2F22)
    static let warmText = dyn(0x8F6227, 0xE2B77C)
    static let danger = dyn(0xC2463A, 0xE2766A)
    static let dangerSoft = dyn(0xFBEEEC, 0x3B2522)
    static let segmentThumb = dyn(0xFFFFFF, 0x3B3F3B)
    static let shadow = dyn(0x1D1D1F, 0x000000, 0.10, 0.45)

    static func prioritySoft(_ p: Priority) -> Color {
        switch p {
        case .high: dyn(0xFBE9E6, 0x3A2220)
        case .medium: dyn(0xFBF3D5, 0x322B15)
        case .low: dyn(0xEAF1FA, 0x1C2735)
        }
    }

    static func priorityInk(_ p: Priority) -> Color {
        switch p {
        case .high: dyn(0xB0493A, 0xEC8F80)
        case .medium: dyn(0x8A6410, 0xDCB45F)
        case .low: dyn(0x3F6C8F, 0x8FB3D6)
        }
    }

    /// The page content width on the website.
    static let contentWidth: CGFloat = 1240
}

extension NSColor {
    static func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }
}

/// The accent family. With macOS's "Multicolor" accent these are exactly the website's
/// green tokens; with a chosen system accent they're derived from it.
struct AccentTokens {
    var base: Color, soft: Color, tint: Color, ring: Color, text: Color, hover: Color

    static let mink = AccentTokens(
        base: W.dyn(0x4A9466, 0x4A9466), soft: W.dyn(0xE4F0E7, 0x22382A),
        tint: W.dyn(0x4A9466, 0x5AA877, 0.065, 0.08), ring: W.dyn(0x4A9466, 0x6EBA89, 0.42, 0.5),
        text: W.dyn(0x2F6B45, 0x8FCCA3), hover: W.dyn(0x3F8559, 0x55A172))

    static func system() -> AccentTokens { derived(from: Color(nsColor: .controlAccentColor)) }

    static func derived(from c: Color) -> AccentTokens {
        AccentTokens(base: c, soft: c.opacity(0.16), tint: c.opacity(0.07), ring: c.opacity(0.45), text: c, hover: c.opacity(0.85))
    }
}

private struct AccentTokensKey: EnvironmentKey { static let defaultValue = AccentTokens.mink }
extension EnvironmentValues {
    var accentTokens: AccentTokens {
        get { self[AccentTokensKey.self] }
        set { self[AccentTokensKey.self] = newValue }
    }
}

// MARK: Card fill shared by panel and window components

/// Card colours for components used in both interfaces: a light veil on the panel's
/// glass, the website's solid surface in the window.
struct CardColors {
    var fill: Color
    var hover: Color
    static let glass = CardColors(
        fill: Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 1, alpha: 0.55) }),
        hover: Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 1, alpha: 0.78) }))
    static let solid = CardColors(fill: W.surface, hover: W.fill)
    static let panelOpaque = CardColors(fill: W.fill, hover: W.fillStrong)
}

private struct CardColorsKey: EnvironmentKey { static let defaultValue = CardColors.glass }
extension EnvironmentValues {
    var cardColors: CardColors {
        get { self[CardColorsKey.self] }
        set { self[CardColorsKey.self] = newValue }
    }
    /// Website task cards: priority as a soft tint over the whole card.
    var priorityTint: Bool {
        get { self[PriorityTintKey.self] }
        set { self[PriorityTintKey.self] = newValue }
    }
}
private struct PriorityTintKey: EnvironmentKey { static let defaultValue = false }

/// `Mink.card` / `Mink.cardHover`: resolves to the interface's card colour.
struct CardFill: ShapeStyle {
    var hover = false
    func resolve(in environment: EnvironmentValues) -> Color {
        hover ? environment.cardColors.hover : environment.cardColors.fill
    }
}

// MARK: Habit palette (exact port of getHabitPalette + the dark re-derivation)

enum HabitPalette {
    struct Colors { let base: Color; let soft: Color; let ink: Color; let on: Color }
    private typealias RGB = (Double, Double, Double)
    nonisolated(unsafe) private static var cache: [String: Colors] = [:]
    private static let lock = NSLock()

    private static func rgb(_ hex: String) -> RGB {
        let h = Array(hex.dropFirst())
        func c(_ i: Int) -> Double { Double(Int(String(h[i...i + 1]), radix: 16) ?? 0) }
        return (c(0), c(2), c(4))
    }
    private static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }
    private static func rounded(_ c: RGB) -> RGB { (c.0.rounded(), c.1.rounded(), c.2.rounded()) }
    private static func luminance(_ c: RGB) -> Double {
        func ch(_ v: Double) -> Double { let x = v / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * ch(c.0) + 0.7152 * ch(c.1) + 0.0722 * ch(c.2)
    }
    private static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let l = [luminance(a), luminance(b)].sorted(by: >)
        return (l[0] + 0.05) / (l[1] + 0.05)
    }
    private static func ns(_ c: RGB) -> NSColor { NSColor(srgbRed: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: 1) }

    static func of(_ value: String) -> Colors {
        let baseHex = HabitOptions.baseHex(value).lowercased()
        lock.lock(); defer { lock.unlock() }
        if let c = cache[baseHex] { return c }
        let base = rgb(baseHex)
        let white: RGB = (255, 255, 255), ink0: RGB = (0x1D, 0x1D, 0x1F)
        let soft = rounded(mix(base, white, 0.86))
        var ink = base
        var amount = 0.1
        while contrast(ink, soft) < 3 && amount <= 0.8 { ink = rounded(mix(base, ink0, amount)); amount += 0.1 }
        let on = contrast(white, base) >= 2.4 ? white : ink0
        // Dark theme (tokens.css): color-mix(habit 24%, #1f2220) and (habit 55%, #f4f3ee).
        let darkSoft = mix((0x1F, 0x22, 0x20), base, 0.24)
        let darkInk = mix((0xF4, 0xF3, 0xEE), base, 0.55)
        func d(_ l: RGB, _ dk: RGB) -> Color { Color(nsColor: NSColor(name: nil) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? ns(dk) : ns(l) }) }
        let colors = Colors(base: Color(nsColor: ns(base)), soft: d(soft, darkSoft), ink: d(ink, darkInk), on: Color(nsColor: ns(on)))
        cache[baseHex] = colors
        return colors
    }
}

// MARK: Website building blocks

extension View {
    /// `.card`: surface, 1 px border, radius 20, the soft card shadow.
    func webCard(padding: CGFloat? = nil) -> some View {
        self.padding(padding ?? 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The shadow belongs to the card's shape only, never its text.
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(W.surface)
                    .shadow(color: W.shadow.opacity(0.45), radius: 10, y: 4)
            }
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(W.border))
    }
}

/// The website's pill buttons (`Button.css`).
struct PillStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, tertiary, danger, dangerGhost }
    var kind: Kind = .primary
    var small = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accentTokens) private var accent

    func makeBody(configuration: Configuration) -> some View {
        StyledPill(configuration: configuration, kind: kind, small: small, enabled: enabled, accent: accent)
    }

    private struct StyledPill: View {
        let configuration: Configuration
        let kind: Kind
        let small: Bool
        let enabled: Bool
        let accent: AccentTokens
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: small ? 13 : 14, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, small ? 14 : 18)
                .frame(height: small ? 30 : 36)
                .foregroundStyle(foreground)
                .background(background, in: Capsule())
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(enabled ? 1 : 0.4)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
                .onHover { hover = $0 && enabled }
        }

        private var foreground: Color {
            switch kind {
            case .primary, .danger: .white
            case .secondary: W.text
            case .ghost: W.text2
            case .tertiary: accent.text
            case .dangerGhost: W.danger
            }
        }

        private var background: Color {
            switch kind {
            case .primary: hover ? accent.hover : accent.base
            case .danger: W.danger
            case .secondary: hover ? W.fillStrong : W.fill
            case .ghost, .tertiary: hover ? W.fill : .clear
            case .dangerGhost: hover ? W.dangerSoft : .clear
            }
        }
    }
}

/// The website's round icon button (ghost).
struct CircleIcon: View {
    let symbol: String
    let label: String
    var size: CGFloat = 30
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.45, weight: .medium))
                .frame(width: size, height: size)
                .background(hover ? W.fill : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .foregroundStyle(W.text2)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// `EmptyState.jsx`.
struct WebEmptyState<Action: View>: View {
    var symbol: String?
    let title: String
    var message: String?
    @ViewBuilder var action: Action
    @Environment(\.accentTokens) private var accent
    var body: some View {
        VStack(spacing: 0) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 20, weight: .regular))
                    .foregroundStyle(accent.base)
                    .frame(width: 48, height: 48)
                    .background(accent.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.bottom, 16)
            }
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(W.text)
            if let message {
                Text(message).font(.system(size: 14)).foregroundStyle(W.text2).multilineTextAlignment(.center)
                    .frame(maxWidth: 340).padding(.top, 4)
            }
            action.padding(.top, 24)
        }
        .padding(.vertical, 48).padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
    }
}

/// `ProgressRing.jsx`: fixed size; only the arc and the number change.
struct WebProgressRing: View {
    let value: Double?
    var size: CGFloat = 84
    var stroke: CGFloat = 8
    @Environment(\.accentTokens) private var accent
    var body: some View {
        let percent = value.map { Int(($0 * 100).rounded()) }
        ZStack {
            Circle().inset(by: stroke / 2).stroke(accent.soft, lineWidth: stroke)
            Circle().inset(by: stroke / 2).trim(from: 0, to: value ?? 0)
                .stroke(accent.base, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity((value ?? 0) > 0 ? 1 : 0)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32), value: value)
            if let percent {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(percent)").font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(percent)))
                    Text("%").font(.system(size: 13, weight: .medium)).foregroundStyle(W.text2)
                }
                .animation(.smooth, value: percent)
            } else {
                Text("—").font(.system(size: 22, weight: .semibold, design: .rounded))
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent.map { "\($0)% complete" } ?? "No completion data yet")
    }
}

/// `HabitIcon.jsx`: emoji, or the icon on the habit's soft tint in its ink.
struct WebHabitIcon: View {
    let habit: Habit
    var size: CGFloat = 32
    var body: some View {
        let p = HabitPalette.of(habit.color)
        WebHabitIconFace(icon: habit.icon, emoji: habit.emoji, palette: p, size: size)
    }
}

struct WebHabitIconFace: View {
    let icon: String
    let emoji: String?
    let palette: HabitPalette.Colors
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size >= 44 ? 12 : (size <= 28 ? 8 : 9), style: .continuous).fill(palette.soft)
            if let emoji {
                Text(emoji).font(.system(size: size >= 44 ? 24 : (size <= 28 ? 15 : 18)))
            } else {
                Image(systemName: HabitOptions.symbol(icon)).font(.system(size: size >= 44 ? 19 : 15, weight: .medium)).foregroundStyle(palette.ink)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Section heading used by the website's cards: title 17/600 and a secondary subtitle.
struct WebSectionTitle: View {
    let title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(W.text).accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(W.text2) }
        }
    }
}

/// The website's segmented control.
struct WebSegmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var value: T
    @Namespace private var thumb
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                let selected = option.0 == value
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { value = option.0 } } label: {
                    Text(option.1).font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? W.text : W.text2)
                        .padding(.horizontal, 14).frame(height: 28)
                        .background {
                            if selected {
                                Capsule().fill(W.segmentThumb).shadow(color: .black.opacity(0.1), radius: 1, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(W.fill, in: Capsule())
    }
}
