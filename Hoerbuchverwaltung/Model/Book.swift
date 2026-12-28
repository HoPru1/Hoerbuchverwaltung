import Foundation
import SwiftData

/// Ein Hörbuch.
///
/// CloudKit verlangt, dass jedes Attribut einen Standardwert hat oder optional
/// ist und dass es keine `.unique`-Attribute gibt. Das muss so bleiben, damit
/// ein iCloud-Sync später ohne Datenmigration möglich ist.
@Model
final class Book {
    var title: String = ""
    var author: String = ""
    var series: String = ""
    var category: String = ""
    /// „Gelesen am“. `nil` heißt: noch nicht gelesen oder Datum unbekannt.
    var readDate: Date?
    var createdAt: Date = Date.now
    /// Verkleinertes Bild. Liegt außerhalb der Datenbankdatei.
    @Attribute(.externalStorage) var photo: Data?
    /// Vorschaubild für Liste und Raster.
    var thumbnail: Data?
    @Relationship(deleteRule: .nullify) var tags: [Tag]? = []
    /// Woher das Hörbuch stammt, auch mehrere Quellen.
    @Relationship(deleteRule: .nullify) var sources: [BookSource]? = []
    @Relationship(deleteRule: .cascade, inverse: \BookNote.book) var notes: [BookNote]? = []

    init(title: String, author: String = "") {
        self.title = title
        self.author = author
        self.createdAt = .now
    }
}

extension Book {
    var sortedTags: [Tag] { (tags ?? []).sortedByName() }
    var sortedSources: [BookSource] { (sources ?? []).sortedByName() }
    var tagNames: [String] { sortedTags.map(\.name) }
    var sourceNames: [String] { sortedSources.map(\.name) }
}

extension ModelContext {
    /// Nur beim ersten Start, damit später gelöschte Tags und Quellen gelöscht bleiben.
    func addDefaultLabelsOnFirstLaunch(defaults: UserDefaults = .standard) throws {
        let key = "defaultLabelsAdded"
        guard !defaults.bool(forKey: key) else { return }
        try addDefaultLabels()
        defaults.set(true, forKey: key)
    }

    private func addDefaultLabels() throws {
        try addDefaults(Tag.self)
        try addDefaults(BookSource.self)
        try save()
    }

    private func addDefaults<Item: BookLabel>(_ type: Item.Type) throws {
        let existing = Set(try fetch(FetchDescriptor<Item>()).map { $0.name.lowercased() })
        for name in Item.defaultNames where !existing.contains(name.lowercased()) { insert(Item(name: name)) }
    }

    /// Löscht alle Hörbücher mit ihren Notizen sowie alle Tags und Quellen und legt die Standardwerte neu an.
    func deleteCollection() throws {
        do {
            // Einzeln statt als Stapel, damit die Verknüpfungen sauber gelöst werden.
            try fetch(FetchDescriptor<Book>()).forEach(delete)
            try fetch(FetchDescriptor<Tag>()).forEach(delete)
            try fetch(FetchDescriptor<BookSource>()).forEach(delete)
            try save()
            try addDefaultLabels()
        } catch {
            rollback()
            throw error
        }
    }
}
