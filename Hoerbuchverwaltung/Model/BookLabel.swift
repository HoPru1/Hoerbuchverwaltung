import Foundation
import SwiftData

/// Gemeinsames von Tags und Quellen: benannte Werte in einer änderbaren Liste,
/// von denen ein Hörbuch mehrere haben kann.
protocol BookLabel: PersistentModel {
    var name: String { get set }
    var createdAt: Date { get }
    var books: [Book]? { get set }
    init(name: String)

    /// Werte, die beim ersten Start angelegt werden.
    static var defaultNames: [String] { get }
    static var wording: BookLabelWording { get }
}

/// Texte für die Oberfläche.
struct BookLabelWording {
    let singular, plural: String
    /// „Neuer Tag“
    let new: String
    /// „einen Tag“
    let indefinite: String
    /// „Der Tag“
    let definite: String
    let symbol: String
    let hint: String
}

@Model
final class Tag {
    var name: String = ""
    var createdAt: Date = Date.now
    @Relationship(deleteRule: .nullify, inverse: \Book.tags) var books: [Book]? = []

    init(name: String) {
        self.name = name
        self.createdAt = .now
    }
}

/// Eine Quelle, aus der Hörbücher stammen, zum Beispiel „Audible“.
@Model
final class BookSource {
    var name: String = ""
    var createdAt: Date = Date.now
    @Relationship(deleteRule: .nullify, inverse: \Book.sources) var books: [Book]? = []

    init(name: String) {
        self.name = name
        self.createdAt = .now
    }
}

extension Tag: BookLabel {
    static var defaultNames: [String] { [] }
    static var wording: BookLabelWording {
        BookLabelWording(singular: "Tag", plural: "Tags", new: "Neuer Tag", indefinite: "einen Tag", definite: "Der Tag",
                         symbol: "tag", hint: "Mit Tags markierst du Hörbücher, zum Beispiel „Favorit“ oder „Für Kinder“.")
    }
}

extension BookSource: BookLabel {
    static var defaultNames: [String] { ["Audible", "Lokale Datei"] }
    static var wording: BookLabelWording {
        BookLabelWording(singular: "Quelle", plural: "Quellen", new: "Neue Quelle", indefinite: "eine Quelle",
                         definite: "Die Quelle", symbol: "tray.full",
                         hint: "Mit Quellen hältst du fest, woher ein Hörbuch stammt, zum Beispiel „Audible“ oder „Lokale Datei“.")
    }
}

extension ModelContext {
    /// Die aktuellen Einträge zu gewählten Namen. Bei doppelten Namen zählt der älteste.
    func labels<Item: BookLabel>(named names: [String]) throws -> [Item] {
        let all = Dictionary(try fetch(FetchDescriptor<Item>()).map { ($0.name.lowercased(), $0) },
                             uniquingKeysWith: { $0.createdAt <= $1.createdAt ? $0 : $1 })
        var seen = Set<String>()
        return names.map { $0.lowercased() }.filter { seen.insert($0).inserted }.compactMap { all[$0] }
    }
}

extension Sequence where Element: BookLabel {
    func sortedByName() -> [Element] {
        sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum BookLabelName {
    /// In der CSV-Datei trennen Komma und Semikolon mehrere Werte einer Zelle.
    static func isValid(_ name: String) -> Bool { !name.contains { $0 == "," || $0 == ";" } }
}
