import Foundation

/// Die Sammlung als ZIP-Datei: Tabelle, Notizen, Bilder der Hörbücher und Hintergrundbild.
///
/// Die Spalte „Bild“ der Tabelle nennt zu jedem Eintrag den Namen seiner Datei im Ordner „Bilder“.
enum CollectionArchive {
    private static let table = "Hoerbuecher.csv"
    private static let noteTable = "Notizen.csv"
    private static let folder = "Bilder"
    private static let backgroundName = "Hintergrundbild.jpg"

    static func write(books: [Book], settings: AppearanceSettings, background: Data?, to url: URL) throws {
        var writer = try ZipWriter(url: url)
        var number = 0
        let export = try CSVExport(books: books, settings: settings) { book in
            guard let photo = book.photo else { return "" }
            number += 1
            let name = fileName(number: number, title: book.title)
            try autoreleasepool { try writer.add("\(folder)/\(name)", photo) }
            return name
        }
        if let background { try writer.add(backgroundName, background) }
        try writer.add(table, export.data)
        if let notes = NoteTable.encode(books) { try writer.add(noteTable, notes) }
        try writer.finish()
    }

    /// Die Nummer macht den Namen eindeutig, der Rest macht ihn lesbar.
    static func fileName(number: Int, title: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let safe = title.components(separatedBy: forbidden).joined(separator: "-")
        return String(format: "%04d ", number) + String(safe.prefix(60)).trimmed + ".jpg"
    }

    // MARK: Lesen

    /// Inhalt einer ZIP-Datei. Ordner werden ignoriert, damit auch neu gepackte Dateien passen.
    struct Contents {
        let table: Data
        let notes: Data?
        private let archive: ZipArchive
        private let paths: [String: String]

        init(data: Data) throws {
            let archive = try ZipArchive(data: data)
            self.archive = archive
            // Der Finder legt zu jeder Datei noch eine unter __MACOSX mit „._“ davor ab.
            let files = archive.names.filter { !$0.hasSuffix("/") && !$0.contains("__MACOSX/") }
                .map { (name: String($0.split(separator: "/").last ?? ""), path: $0) }
                .filter { !$0.name.hasPrefix(".") }
            paths = Dictionary(files.map { ($0.name.lowercased(), $0.path) }, uniquingKeysWith: { first, _ in first })
            let tables = files.filter { $0.name.lowercased().hasSuffix(".csv") && $0.name != noteTable }.sorted { $0.path < $1.path }
            guard let path = (tables.first { $0.name == CollectionArchive.table } ?? tables.first)?.path else {
                throw CSVImport.ImportError.noTable
            }
            table = try archive.contents(of: path)
            notes = try files.first { $0.name == noteTable }.map { try archive.contents(of: $0.path) }
        }

        func contains(_ name: String) -> Bool { paths[name.lowercased()] != nil }
        var hasBackground: Bool { contains(backgroundName) }
        var background: Data? { data(named: backgroundName) }

        func photo(named name: String) -> PhotoProcessing.Result? {
            data(named: name).flatMap(PhotoProcessing.restore)
        }

        private func data(named name: String) -> Data? {
            paths[name.lowercased()].flatMap { try? archive.contents(of: $0) }
        }
    }
}
