import Foundation

enum FuzzyMatcher {
    /// Case-insensitive subsequence match. nil = no match; higher = better.
    /// Bonuses: match at string start, match at word boundary, consecutive matches.
    static func score(query: String, candidate: String) -> Int? {
        if query.isEmpty { return 0 }
        let q = Array(query.lowercased())
        let c = Array(candidate.lowercased())
        var qi = 0
        var total = 0
        var lastMatch = -2
        for (i, ch) in c.enumerated() {
            guard qi < q.count else { break }
            if ch == q[qi] {
                var points = 1
                if i == 0 {
                    points += 8
                } else if !c[i - 1].isLetter && !c[i - 1].isNumber {
                    points += 4
                }
                if i == lastMatch + 1 { points += 2 }
                total += points
                lastMatch = i
                qi += 1
            }
        }
        guard qi == q.count else { return nil }
        return total
    }

    /// Filters to matching tabs, best first.
    ///
    /// The query is split into whitespace-separated tokens; a tab matches only
    /// if EVERY token matches (as a subsequence) its title or URL, so word order
    /// doesn't matter ("drive google" finds "Google Drive"). Each token scores
    /// against title and URL, title weighted double, and the per-token bests are
    /// summed. Matching is diacritic- and case-insensitive. Ties keep input order.
    static func rank(query: String, tabs: [Tab]) -> [Tab] {
        let tokens = query
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        if tokens.isEmpty { return tabs }

        return tabs.enumerated()
            .compactMap { index, tab -> (Tab, Int, Int)? in
                let title = tab.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                let url = tab.url.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                var total = 0
                for token in tokens {
                    let titleScore = score(query: token, candidate: title).map { $0 * 2 }
                    let urlScore = score(query: token, candidate: url)
                    guard let best = [titleScore, urlScore].compactMap({ $0 }).max() else {
                        return nil   // this token matched neither field → tab is out
                    }
                    total += best
                }
                return (tab, total, index)
            }
            .sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }   // score desc, then original order
            .map(\.0)
    }
}
