import Foundation

/// Sortiert Treffer im Suchfeld: Was mit dem Suchwort beginnt, kommt zuerst, dann
/// Wortanfänge, dann „enthält“, dann Buchstaben in der richtigen Reihenfolge
/// („sdc“ findet „Synology Drive Client“). Groß-/Kleinschreibung und Akzente zählen nicht.
public enum SearchRanking {
    public static func rank<T>(_ items: [T], query: String, name: (T) -> String) -> [T] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return items }
        let scored = items.enumerated().compactMap { index, item -> (score: Int, index: Int, item: T)? in
            guard let score = score(normalize(name(item)), needle: needle) else { return nil }
            return (score, index, item)
        }
        return scored
            .sorted { $0.score != $1.score ? $0.score < $1.score : $0.index < $1.index }
            .map(\.item)
    }

    static func score(_ haystack: String, needle: String) -> Int? {
        if haystack.hasPrefix(needle) { return 0 }
        let words = haystack.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0.hasPrefix(needle) }) { return 1 }
        if haystack.contains(needle) { return 2 }
        // Buchstaben in Reihenfolge, aber nicht unbedingt zusammenhängend.
        var remaining = Substring(needle)
        for character in haystack where character == remaining.first {
            remaining = remaining.dropFirst()
            if remaining.isEmpty { return 3 }
        }
        return nil
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespaces)
    }
}
