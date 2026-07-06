enum TabRowParser {
    static let rowSeparator = Character(UnicodeScalar(30))   // ASCII record separator
    static let fieldSeparator = Character(UnicodeScalar(31)) // ASCII unit separator

    static func parse(_ output: String, browser: Browser) -> [Tab] {
        output
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: rowSeparator)
            .compactMap { row in
                let fields = row.split(separator: fieldSeparator, omittingEmptySubsequences: false)
                    .map(String.init)
                guard fields.count == 4,
                      let windowIndex = Int(fields[0]),
                      let tabIndex = Int(fields[1]) else { return nil }
                return Tab(browser: browser, windowIndex: windowIndex, tabIndex: tabIndex,
                           title: fields[2], url: fields[3])
            }
    }
}
