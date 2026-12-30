import Foundation

/// Merkmale, nach denen sich die Sammlung gruppieren und filtern lässt.
enum BookField: String, CaseIterable, Identifiable {
    case author, series, category, source
    var id: Self { self }

    var title: String {
        switch self {
        case .author: "Autor"
        case .series: "Serie"
        case .category: "Kategorie"
        case .source: "Quelle"
        }
    }

    var emptyTitle: String { "Ohne \(title)" }

    /// Werte, die im Editor auch ohne vorhandene Einträge zur Auswahl stehen.
    var presets: [String] {
        switch self {
        case .category: ["Biografie", "Fantasy", "Krimi", "Roman", "Sachbuch", "Science-Fiction", "Thriller"]
        case .author, .series, .source: []
        }
    }

    /// Mindestens ein Wert. Ein leerer Text heißt „ohne Angabe“, mehrere Werte gibt es nur bei der Quelle.
    func values(of book: Book) -> [String] {
        switch self {
        case .author: [book.author]
        case .series: [book.series]
        case .category: [book.category]
        case .source: book.sourceNames.isEmpty ? [""] : book.sourceNames
        }
    }

    func suggestions(in books: [Book]) -> [String] {
        Set(books.distinctValues(self) + presets).filter { !$0.isEmpty }.sorted(by: String.emptyLast)
    }
}

struct BookFilter: Equatable {
    var searchText = ""
    /// Fehlender Schlüssel heißt "alle", ein leerer Text heißt "ohne Angabe".
    var values: [BookField: String] = [:]
    var tag: String?

    var isFiltering: Bool { !values.isEmpty || tag != nil }

    mutating func reset() {
        values = [:]
        tag = nil
    }

    func apply(to books: [Book]) -> [Book] {
        let words = searchText.split(whereSeparator: \.isWhitespace).map(String.init)
        return books.filter { book in
            guard values.allSatisfy({ $0.key.values(of: book).contains($0.value) }) else { return false }
            let tagNames = book.tagNames
            if let tag, !tagNames.contains(tag) { return false }
            let texts = [book.title] + BookField.allCases.flatMap { $0.values(of: book) } + tagNames
            return words.allSatisfy { word in texts.contains { $0.localizedStandardContains(word) } }
        }
    }

    /// Entfernt Filter, deren Wert in der Sammlung nicht mehr vorkommt.
    func pruned(for books: [Book]) -> BookFilter {
        var result = self
        result.values = values.filter { books.distinctValues($0.key).contains($0.value) }
        if let tag, !books.contains(where: { $0.tagNames.contains(tag) }) { result.tag = nil }
        return result
    }
}

struct BookGroup: Identifiable {
    let key: String
    /// `nil`, wenn nicht gruppiert wird.
    let title: String?
    let books: [Book]
    var id: String { key }
    /// Buchstabe für die Leiste am rechten Rand; „#“ für Ziffern, Zeichen und fehlende Angaben.
    var indexLetter: String { key.indexLetter }
}

extension String {
    var indexLetter: String {
        guard let first = trimmed.folding(options: .diacriticInsensitive, locale: nil).uppercased().first,
              first.isLetter else { return "#" }
        return String(first)
    }
}

extension Sequence where Element == Book {
    func distinctValues(_ field: BookField) -> [String] {
        Set(flatMap(field.values(of:))).sorted(by: String.emptyLast)
    }

    /// Nach Titel sortiert, je Anfangsbuchstabe eine Gruppe. „#“ steht wie in der Musik-App am Ende.
    func groupedByLetter() -> [BookGroup] {
        let sorted = grouped(by: nil).flatMap(\.books)
        return Dictionary(grouping: sorted) { $0.title.indexLetter }
            .map { BookGroup(key: $0, title: $0, books: $1) }
            .sorted { ($0.key == "#" ? 1 : 0, $0.key) < ($1.key == "#" ? 1 : 0, $1.key) }
    }

    /// Nach Titel sortiert, auf Wunsch in Gruppen. Ein Hörbuch mit mehreren Quellen steht in jeder passenden Gruppe.
    func grouped(by field: BookField?) -> [BookGroup] {
        let sorted = sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        guard let field else { return sorted.isEmpty ? [] : [BookGroup(key: "", title: nil, books: sorted)] }
        var groups: [String: [Book]] = [:]
        for book in sorted {
            for value in field.values(of: book) { groups[value, default: []].append(book) }
        }
        return groups
            .map { BookGroup(key: $0, title: $0.isEmpty ? field.emptyTitle : $0, books: $1) }
            .sorted { String.emptyLast($0.key, $1.key) }
    }
}
