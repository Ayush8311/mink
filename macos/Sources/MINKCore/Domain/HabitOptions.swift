import Foundation

/// Habit icons and colours, ported from `src/lib/habitOptions.js` / `HabitOptions.kt`.
/// Ids are stored data: never rename. `symbol` is the closest SF Symbol.
public enum HabitOptions {
    public struct Icon: Sendable, Identifiable { public let id: String; public let label: String; public let symbol: String }

    public static let icons: [Icon] = [
        Icon(id: "sunrise", label: "Sunrise", symbol: "sunrise"),
        Icon(id: "dumbbell", label: "Workout", symbol: "dumbbell"),
        Icon(id: "book", label: "Book", symbol: "book"),
        Icon(id: "list", label: "Checklist", symbol: "checklist"),
        Icon(id: "laptop", label: "Laptop", symbol: "laptopcomputer"),
        Icon(id: "notebook", label: "Notebook", symbol: "square.and.pencil"),
        Icon(id: "moon", label: "Moon", symbol: "moon"),
        Icon(id: "water", label: "Water", symbol: "drop"),
        Icon(id: "walk", label: "Walk", symbol: "figure.walk"),
        Icon(id: "apple", label: "Nutrition", symbol: "carrot"),
        Icon(id: "leaf", label: "Leaf", symbol: "leaf"),
        Icon(id: "brain", label: "Mind", symbol: "brain.head.profile"),
        Icon(id: "music", label: "Music", symbol: "music.note"),
        Icon(id: "heart", label: "Heart", symbol: "heart"),
        Icon(id: "coffee", label: "Coffee", symbol: "cup.and.saucer"),
        Icon(id: "bike", label: "Cycling", symbol: "bicycle"),
    ]
    static let iconsById = Dictionary(uniqueKeysWithValues: icons.map { ($0.id, $0) })

    public static let defaultIcon = "leaf"
    public static let defaultColor = "sage"
    public static let maxName = 40

    public static func isIcon(_ id: String?) -> Bool { id.map { iconsById[$0] != nil } ?? false }
    public static func symbol(_ id: String) -> String { (iconsById[id] ?? iconsById[defaultIcon]!).symbol }

    public static let presetColors: [String: String] = [
        "sage": "#5B9A70", "ocean": "#4F7EA8", "clay": "#BC7656", "amber": "#B58C3C",
        "plum": "#8A6DA6", "rose": "#B46A7B", "slate": "#6B7480",
    ]

    /// Picker order: greens, warm tones, cool tones, then neutrals. The value is what gets saved.
    public static let swatches: [(String, String)] = [
        ("sage", "Sage"), ("#3f7a52", "Forest green"), ("#7c8450", "Olive"), ("amber", "Amber"),
        ("clay", "Terracotta"), ("rose", "Dusty rose"), ("plum", "Plum"), ("#9384bd", "Lavender"),
        ("ocean", "Muted blue"), ("slate", "Slate"), ("#8a8379", "Stone"), ("#4f5258", "Charcoal"),
    ]

    public static func normalizeHex(_ input: String?) -> String? {
        var v = (input ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if v.hasPrefix("#") { v.removeFirst() }
        let hex = Set("0123456789abcdef")
        guard v.allSatisfy({ hex.contains($0) }) else { return nil }
        if v.count == 3 { v = v.map { "\($0)\($0)" }.joined() }
        return v.count == 6 ? "#" + v : nil
    }

    public static func normalizeColor(_ value: String?) -> String {
        if let value, presetColors[value] != nil { return value }
        return normalizeHex(value) ?? defaultColor
    }

    /// The colour's base hex ("#rrggbb").
    public static func baseHex(_ value: String) -> String {
        if let p = presetColors[value] { return p }
        if value.count == 7, value.hasPrefix("#"), normalizeHex(value) == value { return value }
        return presetColors[defaultColor]!
    }

    // MARK: Emoji

    /// One emoji (incl. ZWJ sequences, flags, skin tones), or nil.
    public static func firstEmoji(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        for ch in text where isPictographic(ch) { return String(ch) }
        return nil
    }

    static func isPictographic(_ ch: Character) -> Bool {
        guard let first = ch.unicodeScalars.first else { return false }
        if ch.unicodeScalars.contains(where: { $0.value == 0x20E3 }) { return true }
        if first.properties.isEmojiPresentation { return true }
        return first.properties.isEmoji && first.value > 0x2000 && (ch.unicodeScalars.count > 1 || first.value >= 0x2600)
    }

    public static func isEmoji(_ value: String?) -> Bool {
        guard let value, value.utf16.count <= 32 else { return false }
        return firstEmoji(value) == value
    }

    public static let defaultHabits: [(String, String, String)] = [
        ("Wake up early", "sunrise", "amber"),
        ("Exercise", "dumbbell", "clay"),
        ("Read", "book", "ocean"),
        ("Plan the day", "list", "sage"),
        ("Work on a project", "laptop", "slate"),
        ("Journal", "notebook", "plum"),
        ("Sleep on time", "moon", "ocean"),
    ]
}
