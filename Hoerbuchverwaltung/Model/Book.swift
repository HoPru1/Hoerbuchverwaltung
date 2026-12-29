import Foundation
import SwiftData

/// Ein Hörbuch.
///
/// CloudKit verlangt, dass jedes Attribut einen Standardwert hat oder optional
/// ist und dass es keine `.unique`-Attribute gibt. Das muss so bleiben, sonst
/// lässt sich die Datenbank mit iCloud-Sync nicht öffnen.
@Model
final class Book {
    var title: String = ""
    var author: String = ""
    var series: String = ""
    var category: String = ""
    /// „Gehört am“. `nil` heißt: noch nicht gehört oder Datum unbekannt.
    var readDate: Date?
    /// Als gehört markiert, auch ohne Datum. Zum Lesen und Ändern dient `status`.
    private(set) var isMarkedHeard: Bool = false
    /// Als „zu hören“ markiert. Sind beide Markierungen aus und fehlt das Datum, ist der Status leer.
    private(set) var isMarkedToHear: Bool = false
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

/// Hörstatus, kann bei einem Hörbuch auch fehlen. Die Texte stehen auch in der CSV-Datei.
enum ListeningStatus: String, CaseIterable, Identifiable {
    case heard = "gehört", toHear = "zu hören"
    var id: Self { self }
    var title: String { self == .heard ? "Gehört" : "Zu hören" }
    var systemImage: String { self == .heard ? "checkmark.circle" : "headphones" }
}

extension Book {
    /// Ein Datum bei „Gehört am“ heißt immer „gehört“. Jeder andere Status entfernt es deshalb.
    /// `nil` heißt: kein Status gesetzt.
    var status: ListeningStatus? {
        get { isMarkedHeard || readDate != nil ? .heard : isMarkedToHear ? .toHear : nil }
        set {
            isMarkedHeard = newValue == .heard
            isMarkedToHear = newValue == .toHear
            if newValue != .heard { readDate = nil }
        }
    }

    /// Für das Umstellen von Hand: „gehört“ trägt das heutige Datum ein, wenn noch keines da ist.
    /// Der Import setzt nur `status`, denn dort ist das Datum unbekannt.
    func switchStatus(to newStatus: ListeningStatus) {
        status = newStatus
        if newStatus == .heard && readDate == nil { readDate = Calendar.current.startOfDay(for: .now) }
    }

    /// Ein älteres Datum soll nicht durch Wischen verloren gehen. Das heutige darf weg, damit sich ein Versehen zurücknehmen lässt.
    var canSwitchStatusQuickly: Bool { readDate.map(Calendar.current.isDateInToday) ?? true }

    var sortedTags: [Tag] { (tags ?? []).sortedByName() }
    var sortedSources: [BookSource] { (sources ?? []).sortedByName() }
    var tagNames: [String] { sortedTags.map(\.name) }
    var sourceNames: [String] { sortedSources.map(\.name) }
}

extension ModelContext {
    /// Nur beim ersten Start, damit später gelöschte Tags und Quellen gelöscht bleiben.
    func addDefaultLabelsOnFirstLaunch(defaults: UserDefaults = .standard) throws {
        guard !defaults.bool(forKey: Self.defaultLabelsKey) else { return }
        try addDefaultLabels()
        defaults.set(true, forKey: Self.defaultLabelsKey)
    }

    /// Mit iCloud-Sync: nur wenn auch von anderen Geräten nichts gekommen ist.
    func addDefaultLabelsAfterFirstSync(defaults: UserDefaults = .standard) throws {
        guard !defaults.bool(forKey: Self.defaultLabelsKey) else { return }
        let count = try fetchCount(FetchDescriptor<Book>()) + fetchCount(FetchDescriptor<Tag>())
            + fetchCount(FetchDescriptor<BookSource>())
        if count == 0 { try addDefaultLabels() }
        defaults.set(true, forKey: Self.defaultLabelsKey)
    }

    private static var defaultLabelsKey: String { "defaultLabelsAdded" }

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
