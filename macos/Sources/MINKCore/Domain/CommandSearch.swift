import Foundation

public struct CommandSearch: Sendable {
    private let query: String
    private let tokens: [String]
    private let locale: Locale

    public init(_ query: String, locale: Locale = .current) {
        self.locale = locale
        self.query = Self.normalized(query, locale: locale)
        self.tokens = self.query.split(separator: " ").map(String.init)
    }

    public var isEmpty: Bool { tokens.isEmpty }

    /// Exact and prefix title matches outrank aliases and fuzzy results. Every
    /// query word must match a title word or metadata.
    public func score(title: String, keywords: String = "") -> Int? {
        if isEmpty { return 0 }
        let title = Self.normalized(title, locale: locale)
        if title == query { return 1000 }
        if title.hasPrefix(query) { return 850 }
        if title.contains(query) { return 700 }
        let keywords = Self.normalized(keywords, locale: locale)
        let titleWords = title.split(separator: " ")
        let otherWords = keywords.split(separator: " ")
        var total = 0
        for token in tokens {
            if titleWords.contains(where: { $0.hasPrefix(token) }) { total += 90 }
            else if title.contains(token) { total += 75 }
            else if otherWords.contains(where: { $0.hasPrefix(token) }) { total += 55 }
            else if keywords.contains(token) { total += 40 }
            else if token.count >= 3 && titleWords.contains(where: { Self.subsequence(token, in: $0) }) { total += 20 }
            else { return nil }
        }
        return min(total, 650)
    }

    private static func normalized(_ text: String, locale: Locale) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    private static func subsequence(_ text: String, in word: Substring) -> Bool {
        guard word.count <= text.count + 5 else { return false }
        var remaining = text[...]
        for character in word where remaining.first == character { remaining.removeFirst() }
        return remaining.isEmpty
    }
}
