import Foundation

struct NoteEntry: Equatable {
    /// Titel des Hörbuchs.
    var book: String
    /// Unterscheidet Hörbücher mit gleichem Titel. Leer heißt „nicht angegeben“.
    var author = ""
    var title = ""
    var link = ""
    var text = ""
    /// `nil`, wenn die Datei kein lesbares Datum nennt.
    var createdAt: Date?
}

/// Die Notizen als eigene Tabelle in der ZIP-Datei.
enum NoteTable {
    private static let header = ["Hörbuch", "Autor", "Titel", "Link", "Text", "Erstellt"]

    /// `nil`, wenn es keine Notizen gibt.
    static func encode(_ books: [Book]) -> Data? {
        let rows = books.grouped(by: nil).flatMap(\.books).flatMap { book in
            book.sortedNotes.map { [book.title, book.author, $0.title, $0.link, $0.text, $0.createdAt.formatted(.iso8601)] }
        }
        return rows.isEmpty ? nil : CSVCoder.encode([header] + rows)
    }

    /// Zeilen ohne Hörbuch oder ohne Inhalt werden nur gezählt.
    static func parse(_ data: Data) -> (entries: [NoteEntry], skipped: Int) {
        let rows = CSVCoder.decode(data).map(CSVCoder.parse) ?? []
        guard let first = rows.first else { return ([], 0) }
        let columns = header.map { title in
            first.firstIndex { $0.trimmed.caseInsensitiveCompare(title) == .orderedSame }
        }
        var entries: [NoteEntry] = [], skipped = 0
        for row in rows.dropFirst() {
            let cells = columns.map { index in index.flatMap { $0 < row.count ? row[$0].trimmed : nil } ?? "" }
            guard !cells[0].isEmpty, !(cells[2] + cells[3] + cells[4]).isEmpty else {
                skipped += 1
                continue
            }
            entries.append(NoteEntry(book: cells[0], author: cells[1], title: cells[2], link: cells[3], text: cells[4],
                                     createdAt: try? Date(cells[5], strategy: .iso8601)))
        }
        return (entries, skipped)
    }
}
