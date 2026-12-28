import Foundation

struct Message {
    let title: String
    let text: String
}

extension Optional {
    var isPresent: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}

extension String {
    static func emptyLast(_ a: String, _ b: String) -> Bool {
        if a.isEmpty != b.isEmpty { return b.isEmpty }
        return a.localizedStandardCompare(b) == .orderedAscending
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Sequence where Element == String {
    /// Passende Werte zum getippten Text: erst solche, die so beginnen, dann solche, die ihn enthalten.
    func completions(for input: String, limit: Int = 5) -> [String] {
        let query = input.trimmed
        guard !query.isEmpty else { return [] }
        let matches = filter { $0.localizedStandardContains(query) && $0 != query }
        let isPrefix = { (value: String) in
            value.range(of: query, options: [.anchored, .caseInsensitive, .diacriticInsensitive], locale: .current) != nil
        }
        return Array((matches.filter(isPrefix) + matches.filter { !isPrefix($0) }).prefix(limit))
    }
}
