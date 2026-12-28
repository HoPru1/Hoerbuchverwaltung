import SwiftUI
import UniformTypeIdentifiers

struct CSVExport {
    let data: Data

    /// `photoName` liefert den Dateinamen des Bildes; nur dann bekommt die Tabelle die Spalte „Bild“.
    init(books: [Book], settings: AppearanceSettings = AppearanceSettings(),
         photoName: ((Book) throws -> String)? = nil) throws {
        let header = ImportField.allCases.filter { $0 != .photo || photoName != nil }.map(\.title)
        let rows = try books.grouped(by: nil).flatMap(\.books).map { book in
            var row = Self.row(book)
            if let photoName { row.append(try photoName(book)) }
            return row
        }
        data = CSVCoder.encode([header] + rows + settings.rows(width: header.count))
    }

    /// Reihenfolge wie in `ImportField`, ohne das Bild.
    private static func row(_ book: Book) -> [String] {
        [book.author, book.title, book.series, book.category, book.sourceNames.joined(separator: ", "),
         book.status?.rawValue ?? "", book.readDate.map(formatDate) ?? "", book.tagNames.joined(separator: ", ")]
    }

    static func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter.string(from: date)
    }
}

/// Fertige Exportdatei für den Sichern-Dialog.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText, .zip]

    private enum Source {
        case data(Data)
        case file(URL)
    }

    private let source: Source
    let contentType: UTType

    init(csv: CSVExport) {
        source = .data(csv.data)
        contentType = .commaSeparatedText
    }

    init(zip: URL) {
        source = .file(zip)
        contentType = .zip
    }

    init(configuration: ReadConfiguration) throws {
        source = .data(configuration.file.regularFileContents ?? Data())
        contentType = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        switch source {
        case .data(let data): FileWrapper(regularFileWithContents: data)
        case .file(let url): try FileWrapper(url: url)
        }
    }

    /// Hier entsteht die ZIP-Datei, bevor sie gesichert wird.
    static var temporaryArchive: URL { URL.temporaryDirectory.appending(path: "Export.zip") }

    static var defaultFileName: String {
        "Hörbücher " + Date.now.formatted(.iso8601.year().month().day())
    }
}
