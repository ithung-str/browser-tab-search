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

    /// Filters to matching tabs, best first. Title matches count double.
    static func rank(query: String, tabs: [Tab]) -> [Tab] {
        if query.isEmpty { return tabs }
        return tabs
            .compactMap { tab -> (Tab, Int)? in
                let titleScore = score(query: query, candidate: tab.title).map { $0 * 2 }
                let urlScore = score(query: query, candidate: tab.url)
                guard let best = [titleScore, urlScore].compactMap({ $0 }).max() else { return nil }
                return (tab, best)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }
}
