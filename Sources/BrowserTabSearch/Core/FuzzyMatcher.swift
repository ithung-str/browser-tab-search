import Foundation

enum FuzzyMatcher {
    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// Substring score of one token against one field. nil = the token does not
    /// appear (contiguously) in the candidate. Higher = better: a prefix match
    /// beats a word-boundary match beats a mid-word match, and earlier wins.
    /// Matching is case- and diacritic-insensitive. Empty query scores 0.
    static func score(query: String, candidate: String) -> Int? {
        if query.isEmpty { return 0 }
        let hay = fold(candidate)
        let needle = fold(query)
        guard let range = hay.range(of: needle) else { return nil }

        let pos = hay.distance(from: hay.startIndex, to: range.lowerBound)
        var points = 100
        if pos == 0 {
            points += 50                                   // prefix of the field
        } else {
            let before = hay[hay.index(before: range.lowerBound)]
            if !before.isLetter && !before.isNumber {
                points += 25                               // start of a word
            }
        }
        points -= min(pos, 40)                             // earlier is a little better
        return points
    }

    /// Filters to matching tabs, best first.
    ///
    /// The query is split into whitespace-separated tokens; a tab matches only
    /// if EVERY token appears (as a substring) in its title or URL, so word
    /// order doesn't matter ("drive google" finds "Google Drive"). Each token
    /// scores against title and URL, title weighted double, and the per-token
    /// bests are summed. `auxiliaryText` adds invisible searchable words per tab
    /// (e.g. "call" for call tabs); `boost` adds a per-tab bonus (e.g. pick
    /// history); an empty query returns all tabs ordered by boost alone.
    /// Ties keep input order.
    static func rank(query: String, tabs: [Tab],
                     auxiliaryText: (Tab) -> String = { _ in "" },
                     boost: (Tab) -> Int = { _ in 0 }) -> [Tab] {
        let tokens = fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens.isEmpty {
            return tabs.enumerated()
                .map { ($0.element, boost($0.element), $0.offset) }
                .sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }
                .map(\.0)
        }

        return tabs.enumerated()
            .compactMap { index, tab -> (Tab, Int, Int)? in
                let aux = auxiliaryText(tab)
                var total = 0
                for token in tokens {
                    let titleScore = score(query: token, candidate: tab.title).map { $0 * 2 }
                    let urlScore = score(query: token, candidate: tab.url)
                    let auxScore = aux.isEmpty ? nil : score(query: token, candidate: aux)
                    guard let best = [titleScore, urlScore, auxScore].compactMap({ $0 }).max() else {
                        return nil   // token in no field → tab is out
                    }
                    total += best
                }
                return (tab, total + boost(tab), index)
            }
            .sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }   // score desc, then original order
            .map(\.0)
    }
}
