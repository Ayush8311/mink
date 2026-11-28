import Foundation
import MINKCore
import Testing

@Suite struct CommandSearchTests {
    @Test func ranksExactAndPrefixAboveNotesAndFuzzyMatches() throws {
        let search = CommandSearch("café")
        let exact = try #require(search.score(title: "Cafe"))
        let prefix = try #require(search.score(title: "Café checklist"))
        let notes = try #require(search.score(title: "Call", keywords: "Meet at the café"))
        #expect(exact > prefix && prefix > notes)
        #expect(CommandSearch("pmdr").score(title: "Pomodoro") != nil)
        #expect(CommandSearch("calendar sync").score(title: "Account", keywords: "calendar cloud sync") != nil)
        #expect(CommandSearch("calendar sync").score(title: "Account", keywords: "calendar") == nil)
    }
}
