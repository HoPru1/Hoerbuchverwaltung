import Foundation
import SwiftData

enum ImportField: CaseIterable, Identifiable {
    case author, title, series, category, sources, status, readDate, tags, photo
    var id: Self { self }

    var title: String {
        switch self {
        case .author: "Autor"
        case .title: "Titel"
        case .series: "Serie"
        case .category: "Kategorie"
        case .sources: "Quelle"
        case .status: "Status"
        case .readDate: "Gehört am"
        case .tags: "Tags"
        case .photo: "Bild"
        }
    }

    private var aliases: [String] {
        switch self {
        case .author: ["autor", "autoren", "autorin", "autor/in", "autor:in", "verfasser", "schriftsteller", "author"]
        case .title: ["titel", "name", "hörbuch", "buch", "buchtitel", "bezeichnung", "title"]
        case .series: ["serie", "reihe", "buchreihe", "series"]
        case .category: ["kategorie", "genre", "category"]
        case .sources: ["quelle", "quellen", "herkunft", "anbieter", "plattform", "source"]
        case .status: ["status", "hörstatus"]
        // „Gelesen“ hieß es in früheren Exporten.
        case .readDate: ["gehört am", "gehört", "gelesen am", "gelesen", "read"]
        case .tags: ["tags", "tag", "schlagwörter"]
        case .photo: ["bild", "cover", "foto", "bilddatei"]
        }
    }

    func matches(_ header: String) -> Bool { aliases.contains(header.trimmed.lowercased()) }
}

/// Eine Zeile der Tabelle. Leere Angaben heißen „nicht angegeben“.
struct ImportEntry: Equatable {
    var title: String
    var values: [BookField: String] = [:]
    var status: ListeningStatus?
    var readDate: Date?
    var sources: [String] = []
    var tags: [String] = []
    /// Dateiname des Bildes, nur wenn es in der ZIP-Datei vorhanden ist.
    var photoName: String?
}

/// Eine eingelesene CSV-Datei samt Zuordnung der Spalten zu den Feldern.
struct CSVImport: Identifiable {
    enum ImportError: LocalizedError {
        case unreadable, empty, noTable
        var errorDescription: String? {
            switch self {
            case .unreadable: "Die Datei konnte nicht als Text gelesen werden."
            case .empty: "Die Datei enthält keine Daten."
            case .noTable: "In der ZIP-Datei ist keine CSV-Tabelle."
            }
        }
    }

    struct Result {
        var entries: [ImportEntry] = []
        /// Zeilen ohne Titel.
        var skippedRows = 0
        var unreadableDates = 0
        var unreadableStatuses = 0
        /// In der Tabelle genannte Bilder, die in der ZIP-Datei fehlen.
        var missingPhotos = 0
        var photoNames: [String] { entries.compactMap(\.photoName) }
    }

    let id = UUID()
    let fileName: String
    /// Einstellungen aus der Datei; ihre Zeilen zählen nicht zu den Einträgen.
    let settings: AppearanceSettings
    /// Bilder, wenn die Tabelle aus einer ZIP-Datei stammt.
    let archive: CollectionArchive.Contents?
    let notes: [NoteEntry]
    /// Notizen ohne Hörbuch oder ohne Inhalt.
    let skippedNotes: Int
    private let rows: [[String]]
    /// Zeilen vor der Überschrift, z. B. der von Numbers mitexportierte Tabellenname.
    private let leadingRows: Int

    var hasHeader: Bool
    var columns: [ImportField: Int] = [:]

    init(data: Data, fileName: String) throws {
        archive = ZipArchive.isZip(data) ? try CollectionArchive.Contents(data: data) : nil
        (notes, skippedNotes) = archive?.notes.map(NoteTable.parse) ?? ([], 0)
        guard let text = CSVCoder.decode(archive?.table ?? data) else { throw ImportError.unreadable }
        let allRows = CSVCoder.parse(text)
        settings = AppearanceSettings(rows: allRows)
        let rows = allRows.filter { !AppearanceSettings.isSettingRow($0) }
        guard !rows.isEmpty || !settings.isEmpty else { throw ImportError.empty }
        self.rows = rows
        self.fileName = fileName

        let headerIndex = rows.prefix(10).firstIndex { row in
            ImportField.allCases.filter { field in row.contains(where: field.matches) }.count >= 2
        }
        leadingRows = headerIndex ?? 0
        hasHeader = headerIndex != nil
        if let headerIndex {
            for field in ImportField.allCases { columns[field] = rows[headerIndex].firstIndex(where: field.matches) }
        } else if !rows.isEmpty {
            columns[.title] = 0
        }
    }

    var columnTitles: [String] {
        let width = rows.map(\.count).max() ?? 0
        let first = rows.indices.contains(leadingRows) ? rows[leadingRows] : []
        return (0..<width).map { index in
            let text = index < first.count ? first[index].trimmed : ""
            if text.isEmpty { return "Spalte \(index + 1)" }
            return hasHeader ? text : "Spalte \(index + 1) (\(text))"
        }
    }

    func result() -> Result {
        var result = Result()
        for row in rows.dropFirst(leadingRows + (hasHeader ? 1 : 0)) {
            func cell(_ field: ImportField) -> String {
                guard let index = columns[field], index < row.count else { return "" }
                return row[index].trimmed
            }
            guard !cell(.title).isEmpty else {
                result.skippedRows += 1
                continue
            }
            var entry = ImportEntry(title: cell(.title))
            let texts: [(BookField, ImportField)] = [
                (.author, .author), (.series, .series), (.category, .category),
            ]
            for (target, source) in texts where !cell(source).isEmpty { entry.values[target] = cell(source) }
            entry.status = Self.status(from: cell(.status))
            if entry.status == nil && !cell(.status).isEmpty { result.unreadableStatuses += 1 }
            // Statt eines Datums steht in der Spalte „Gelesen“ oft nur „Ja“ oder „Nein“.
            entry.readDate = Self.date(from: cell(.readDate))
            if entry.readDate != nil {
                entry.status = .heard
            } else if let status = Self.status(from: cell(.readDate)) {
                entry.status = entry.status ?? status
            } else if !cell(.readDate).isEmpty {
                result.unreadableDates += 1
            }
            entry.sources = Self.list(from: cell(.sources))
            entry.tags = Self.list(from: cell(.tags))
            if let archive, !cell(.photo).isEmpty {
                if archive.contains(cell(.photo)) { entry.photoName = cell(.photo) } else { result.missingPhotos += 1 }
            }
            result.entries.append(entry)
        }
        return result
    }

    /// Liest die Bilder samt Vorschau. Dauert bei vielen Bildern, deshalb im Hintergrund aufrufen.
    func loadPhotos(_ names: [String]) -> [String: PhotoProcessing.Result] {
        guard let archive else { return [:] }
        return Dictionary(uniqueKeysWithValues: Set(names).compactMap { name in
            autoreleasepool { archive.photo(named: name).map { (name, $0) } }
        })
    }

    /// Versteht "17.12.2026", "17.12.26", "2026-12-17" und "12/17/2026".
    static func date(from text: String) -> Date? {
        let text = text.trimmed
        guard !text.isEmpty else { return nil }
        for format in ["d.M.yyyy", "d.M.yy", "yyyy-MM-dd", "M/d/yyyy"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "de_DE_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = format
            formatter.isLenient = false
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    static func status(from text: String) -> ListeningStatus? {
        switch text.trimmed.lowercased() {
        case "gehört", "gelesen", "ja", "x", "✓": .heard
        case "zu hören", "nicht gehört", "ungehört", "nein": .toHear
        default: nil
        }
    }

    /// Tags und Quellen stehen durch Komma oder Semikolon getrennt in einer Zelle.
    static func list(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { String($0).trimmed }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

enum ImportMode: CaseIterable, Identifiable {
    case merge, append
    var id: Self { self }

    var title: String {
        switch self {
        case .merge: "Abgleichen"
        case .append: "Alles hinzufügen"
        }
    }

    var explanation: String {
        switch self {
        case .merge: "Hörbücher mit gleichem Titel und Autor bekommen die Angaben und das Bild aus der Datei. Was dort leer ist, bleibt in der App, wie es ist. Alle anderen Zeilen werden neu angelegt. Gelöscht wird nichts."
        case .append: "Jede Zeile wird als neues Hörbuch angelegt, auch wenn es das schon gibt."
        }
    }
}

struct ImportSummary: Equatable {
    var added = 0
    var updated = 0
    var unchanged = 0
    var addedNotes = 0
    /// Notizen, deren Hörbuch weder in der Datei noch in der Sammlung steht.
    var orphanedNotes = 0
}

extension Book {
    /// Übernimmt alle vorhandenen Angaben. Liefert `true`, wenn sich etwas geändert hat.
    fileprivate func update(from entry: ImportEntry, photo newPhoto: PhotoProcessing.Result?,
                            tags findTags: ([String]) -> [Tag], sources findSources: ([String]) -> [BookSource]) -> Bool {
        var changed = false
        func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<Book, Value>, _ value: Value?) {
            guard let value, self[keyPath: path] != value else { return }
            self[keyPath: path] = value
            changed = true
        }
        set(\.author, entry.values[.author])
        set(\.series, entry.values[.series])
        set(\.category, entry.values[.category])
        if let status = entry.status { set(\.status, .some(status)) }
        if let date = entry.readDate { set(\.readDate, .some(date)) }
        func differs(_ new: [String], from old: [String]) -> Bool {
            !new.isEmpty && Set(new.map { $0.lowercased() }) != Set(old.map { $0.lowercased() })
        }
        if differs(entry.tags, from: tagNames) {
            tags = findTags(entry.tags)
            changed = true
        }
        if differs(entry.sources, from: sourceNames) {
            sources = findSources(entry.sources)
            changed = true
        }
        if let newPhoto, photo != newPhoto.photo {
            photo = newPhoto.photo
            thumbnail = newPhoto.thumbnail
            changed = true
        }
        return changed
    }
}

extension ModelContext {
    /// `photos`: eingelesene Bilder nach Dateiname.
    func importEntries(_ entries: [ImportEntry], notes: [NoteEntry] = [],
                       mode: ImportMode, photos: [String: PhotoProcessing.Result] = [:]) throws -> ImportSummary {
        var summary = ImportSummary()
        do {
            // Jedes vorhandene Hörbuch wird höchstens einmal zugeordnet. So bleiben
            // doppelte Zeilen einer Datei erhalten und ein zweiter Import ändert nichts.
            var existing: [String: [Book]] = [:]
            if mode == .merge {
                let all = try fetch(FetchDescriptor<Book>(sortBy: [SortDescriptor(\.createdAt)]))
                existing = Dictionary(grouping: all) { $0.title.matchKey }
            }
            let findTags = try labelFinder(Tag.self), findSources = try labelFinder(BookSource.self)

            var targets: [Book] = []
            for entry in entries {
                let photo = entry.photoName.flatMap { photos[$0] }
                let key = entry.title.matchKey
                if let index = existing[key]?.firstIndex(matchingAuthor: entry.values[.author] ?? ""),
                   let match = existing[key]?.remove(at: index) {
                    targets.append(match)
                    let changed = match.update(from: entry, photo: photo, tags: findTags, sources: findSources)
                    if changed { summary.updated += 1 } else { summary.unchanged += 1 }
                } else {
                    let book = Book(title: entry.title)
                    insert(book)
                    targets.append(book)
                    _ = book.update(from: entry, photo: photo, tags: findTags, sources: findSources)
                    summary.added += 1
                }
            }
            try importNotes(notes, into: targets, mode: mode, summary: &summary)
            try save()
        } catch {
            rollback()
            throw error
        }
        return summary
    }

    /// Liefert zu Namen die vorhandenen Tags oder Quellen und legt fehlende neu an.
    private func labelFinder<Item: BookLabel>(_ type: Item.Type) throws -> ([String]) -> [Item] {
        var itemsByName = Dictionary(try fetch(FetchDescriptor<Item>()).map { ($0.name.lowercased(), $0) },
                                     uniquingKeysWith: { first, _ in first })
        return { names in
            names.map { name in
                if let item = itemsByName[name.lowercased()] { return item }
                let item = Item(name: name)
                self.insert(item)
                itemsByName[name.lowercased()] = item
                return item
            }
        }
    }

    /// Beim Abgleichen kommt eine Notiz nur dazu, wenn es sie noch nicht gibt. Bei mehreren Hörbüchern mit
    /// gleichem Titel und Autor kommt die Notiz zum ersten davon.
    private func importNotes(_ notes: [NoteEntry], into targets: [Book], mode: ImportMode,
                             summary: inout ImportSummary) throws {
        guard !notes.isEmpty else { return }
        let all = try fetch(FetchDescriptor<Book>(sortBy: [SortDescriptor(\.createdAt)]))
        // Die Hörbücher aus der Datei zuerst, damit sie Vorrang haben.
        let books = Dictionary(grouping: targets + all) { $0.title.matchKey }
        func key(_ book: Book, _ title: String, _ link: String, _ text: String) -> [String] {
            [book.title.matchKey, book.author.matchKey, title, link, text]
        }
        var existing: [[String]: Int] = [:]
        if mode == .merge {
            for book in all {
                for note in book.notes ?? [] { existing[key(book, note.title, note.link, note.text), default: 0] += 1 }
            }
        }
        for entry in notes {
            guard let candidates = books[entry.book.matchKey],
                  let index = candidates.firstIndex(matchingAuthor: entry.author) else {
                summary.orphanedNotes += 1
                continue
            }
            let book = candidates[index]
            let entryKey = key(book, entry.title, entry.link, entry.text)
            if let count = existing[entryKey], count > 0 {
                existing[entryKey] = count - 1
                continue
            }
            let note = BookNote(title: entry.title, text: entry.text, link: entry.link, createdAt: entry.createdAt ?? .now)
            insert(note)
            note.book = book
            summary.addedNotes += 1
        }
    }
}

private extension String {
    /// Groß- und Kleinschreibung sowie Leerzeichen am Rand zählen beim Abgleichen nicht.
    var matchKey: String { trimmed.lowercased() }
}

private extension Array where Element == Book {
    /// Unter Hörbüchern mit gleichem Titel: zuerst das mit demselben Autor, sonst eines, bei dem
    /// der Autor auf einer der beiden Seiten fehlt. Ein anderer Autor heißt anderes Hörbuch.
    func firstIndex(matchingAuthor author: String) -> Int? {
        let author = author.matchKey
        return firstIndex { $0.author.matchKey == author }
            ?? firstIndex { author.isEmpty || $0.author.matchKey.isEmpty }
    }
}
