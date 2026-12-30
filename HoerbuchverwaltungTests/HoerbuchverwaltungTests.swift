import CoreData
import Foundation
import SwiftData
import Testing
import UIKit
@testable import Hoerbuchverwaltung

/// Swift Testing bringt einen eigenen Typ `Tag` mit; gemeint ist hier immer der Tag der Sammlung.
private typealias Tag = Hoerbuchverwaltung.Tag

@MainActor
struct CollectionTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws { container = try .sammlung(inMemory: true) }

    private func books() throws -> [Book] { try context.fetch(FetchDescriptor<Book>()) }
    private func sourceNames() throws -> [String] { try context.fetch(FetchDescriptor<BookSource>()).map(\.name).sorted() }

    private func source(_ name: String) -> BookSource {
        let source = BookSource(name: name)
        context.insert(source)
        return source
    }

    private func tagNames() throws -> [String] { try context.fetch(FetchDescriptor<Tag>()).map(\.name).sorted() }

    @discardableResult
    private func add(_ title: String, author: String = "", series: String = "", category: String = "",
                     sources: [BookSource] = [], tags: [Tag] = []) -> Book {
        let book = Book(title: title, author: author)
        context.insert(book)
        book.series = series
        book.category = category
        book.sources = sources
        book.tags = tags
        return book
    }

    @Test func savesEveryField() throws {
        let book = add("Der Hobbit", author: "J. R. R. Tolkien", series: "Mittelerde", category: "Fantasy",
                       sources: [source("Lokale Datei"), source("Audible")])
        book.readDate = Date(timeIntervalSince1970: 1_700_000_000)
        book.photo = Data([1, 2, 3])
        try context.save()

        let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<Book>()).first)
        #expect(saved.title == "Der Hobbit")
        #expect(BookField.allCases.map { $0.values(of: saved) }
            == [["J. R. R. Tolkien"], ["Mittelerde"], ["Fantasy"], ["Audible", "Lokale Datei"]])
        #expect(saved.readDate == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(saved.photo == Data([1, 2, 3]))
    }

    @Test func statusAndDateFitTogether() throws {
        let book = add("A")
        #expect(book.status == nil)
        book.status = .heard
        #expect(book.readDate == nil)
        try context.save()
        #expect(try ModelContext(container).fetch(FetchDescriptor<Book>()).first?.status == .heard)
        book.status = .toHear
        // Hörbücher aus der Zeit vor dem Status haben nur ein Datum.
        book.readDate = .now
        #expect(book.status == .heard)
        book.status = .toHear
        #expect(book.readDate == nil)
        #expect(book.status == .toHear)
        book.status = .heard
        book.readDate = .now
        book.status = nil
        #expect(book.readDate == nil)
        #expect(book.status == nil)
    }

    @Test func switchingToHeardFillsMissingDate() throws {
        let book = add("A")
        book.switchStatus(to: .heard)
        #expect(book.readDate == Calendar.current.startOfDay(for: .now))
        #expect(book.canSwitchStatusQuickly)
        book.switchStatus(to: .toHear)
        #expect(book.readDate == nil)
        #expect(book.status == .toHear)
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        book.readDate = old
        book.switchStatus(to: .heard)
        #expect(book.readDate == old)
        #expect(!book.canSwitchStatusQuickly)
    }

    @Test func searchesAllFieldsAndTags() throws {
        let tag = Tag(name: "Favorit")
        context.insert(tag)
        add("Der Hobbit", author: "J. R. R. Tolkien", series: "Mittelerde", sources: [source("Audible")])
        add("Der Schwarm", author: "Frank Schätzing", category: "Thriller", sources: [source("Lokale Datei")], tags: [tag])
        func found(_ text: String) throws -> [String] {
            BookFilter(searchText: text).apply(to: try books()).map(\.title)
        }
        #expect(try found("tolkien hob") == ["Der Hobbit"])
        #expect(try found("mittel audible") == ["Der Hobbit"])
        #expect(try found("schatz favor lokal thrill") == ["Der Schwarm"])
        #expect(try found("tolkien lokal").isEmpty)
        #expect(try found("").count == 2)
    }

    @Test func filtersCombineAndEmptyMeansMissing() throws {
        add("A", author: "X", series: "Eins")
        add("B", author: "X", series: "Zwei")
        add("C")
        #expect(BookFilter(values: [.author: "X", .series: "Zwei"]).apply(to: try books()).map(\.title) == ["B"])
        #expect(BookFilter(values: [.author: ""]).apply(to: try books()).map(\.title) == ["C"])
    }

    @Test func pruningRemovesOnlyVanishedValues() throws {
        add("A", author: "X")
        let filter = BookFilter(searchText: "a", values: [.author: "X", .series: "Eins"], tag: "weg")
        #expect(filter.pruned(for: try books()) == BookFilter(searchText: "a", values: [.author: "X"]))
    }

    @Test func groupsAreSortedWithMissingValuesLast() throws {
        let audible = source("Audible"), local = source("Lokale Datei")
        add("Teil 10", sources: [local])
        add("Teil 2", sources: [local, audible])
        add("Ohne")
        let groups = try books().grouped(by: .source)
        #expect(groups.map(\.title) == ["Audible", "Lokale Datei", "Ohne Quelle"])
        // Ein Hörbuch aus zwei Quellen steht in beiden Gruppen.
        #expect(groups.map { $0.books.map(\.title) } == [["Teil 2"], ["Teil 2", "Teil 10"], ["Ohne"]])
        #expect(try books().grouped(by: nil).map(\.books.count) == [3])
    }

    @Test func lettersIgnoreAccentsAndPutTheRestLast() throws {
        for title in ["1984", "Ödland", "Anna", "oben", "ähnlich", "„Zitat“"] { add(title) }
        let groups = try books().groupedByLetter()
        #expect(groups.map(\.key) == ["A", "O", "#"])
        #expect(groups[0].books.map(\.title) == ["ähnlich", "Anna"])
        #expect(["", " ß", "Élan"].map(\.indexLetter) == ["#", "S", "E"])
    }

    @Test func sourceFilterFindsBooksWithSeveralSources() throws {
        let audible = source("Audible"), local = source("Lokale Datei")
        add("A", sources: [audible, local])
        add("B", sources: [local])
        add("C")
        func found(_ value: String) throws -> [String] {
            BookFilter(values: [.source: value]).apply(to: try books()).map(\.title).sorted()
        }
        #expect(try found("Audible") == ["A"])
        #expect(try found("Lokale Datei") == ["A", "B"])
        #expect(try found("") == ["C"])
        #expect(try books().distinctValues(.source) == ["Audible", "Lokale Datei", ""])
    }

    @Test func sourcesCanBeRenamedAndDeleted() throws {
        let audible = source("Audible"), local = source("Lokale Datei")
        add("A", sources: [audible, local])
        try context.save()
        local.name = "NAS"
        context.delete(audible)
        try context.save()
        #expect(try books().map(\.sourceNames) == [["NAS"]])
        #expect(!BookLabelName.isValid("Audible, NAS"))
        #expect(!BookLabelName.isValid("Audible; NAS"))
        #expect(BookLabelName.isValid("Lokale Datei"))
    }

    @Test func suggestionsContainPresetsWithoutDuplicates() throws {
        add("A", category: "Krimi")
        add("B", category: "Hörspiel")
        #expect(BookField.category.suggestions(in: try books())
            == ["Biografie", "Fantasy", "Hörspiel", "Krimi", "Roman", "Sachbuch", "Science-Fiction", "Thriller"])
    }

    @Test func defaultLabelsAreAddedOnlyOnce() throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try context.addDefaultLabelsOnFirstLaunch(defaults: defaults)
        #expect(try tagNames().isEmpty)
        #expect(try sourceNames() == ["Audible", "Lokale Datei"])
        try context.fetch(FetchDescriptor<BookSource>()).forEach(context.delete)
        try context.save()
        try context.addDefaultLabelsOnFirstLaunch(defaults: defaults)
        #expect(try sourceNames().isEmpty)
    }

    // MARK: iCloud-Sync

    @Test func modelFollowsTheCloudKitRules() throws {
        let model = try #require(NSManagedObjectModel.makeManagedObjectModel(
            for: [Book.self, Tag.self, BookSource.self, BookNote.self]))
        #expect(model.entities.count == 4)
        for entity in model.entities {
            #expect(entity.uniquenessConstraints.isEmpty)
            for (name, attribute) in entity.attributesByName {
                #expect(attribute.isOptional || attribute.defaultValue != nil, "\(entity.name ?? "").\(name)")
            }
            for (name, relationship) in entity.relationshipsByName {
                #expect(relationship.isOptional && relationship.inverseRelationship != nil
                    && relationship.deleteRule != .denyDeleteRule, "\(entity.name ?? "").\(name)")
            }
        }
    }

    /// Der Sync überträgt anhand des Änderungsverlaufs. Der muss auch ohne Sync schon entstehen.
    @Test func changesAreRecordedWithoutSync() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = ModelConfiguration(url: folder.appending(path: "test.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: Book.self, Tag.self, BookSource.self, BookNote.self, configurations: configuration)
        container.mainContext.insert(Book(title: "Der Hobbit"))
        try container.mainContext.save()
        #expect(try !container.mainContext.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).isEmpty)
    }

    @Test func mergingKeepsTheOldestLabelAndAllBooks() throws {
        let newer = source("audible"), older = source("Audible"), other = source("NAS")
        older.createdAt = Date(timeIntervalSince1970: 1)
        add("A", sources: [older])
        add("B", sources: [newer, other])
        add("C", sources: [older, newer])
        try context.save()
        try context.mergeDuplicateLabels()
        #expect(try sourceNames() == ["Audible", "NAS"])
        #expect(try books().sorted { $0.title < $1.title }.map(\.sourceNames) == [["Audible"], ["Audible", "NAS"], ["Audible"]])
    }

    @Test func defaultsAfterFirstSyncOnlyForAnEmptyCollection() throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let own = source("CD")
        try context.addDefaultLabelsAfterFirstSync(defaults: defaults)
        #expect(try sourceNames() == ["CD"])
        defaults.removePersistentDomain(forName: suite)
        context.delete(own)
        try context.save()
        try context.addDefaultLabelsAfterFirstSync(defaults: defaults)
        #expect(try sourceNames() == ["Audible", "Lokale Datei"])
    }

    @Test func findsLabelsByNameAndNoticesDeletedOnes() throws {
        let nas = source("NAS")
        let book = add("A", sources: [nas])
        try context.save()
        let found: [BookSource] = try context.labels(named: ["nas", "NAS", "Fehlt"])
        #expect(found.map(\.name) == ["NAS"])
        #expect(try context.stillContains(book))
        context.delete(book)
        try context.save()
        #expect(try !context.stillContains(book))
    }

    @Test func deletingATagKeepsTheBook() throws {
        let tag = Tag(name: "Weg")
        context.insert(tag)
        add("A", tags: [tag])
        try context.save()
        context.delete(tag)
        try context.save()
        #expect(try books().map(\.tagNames) == [[]])
    }

    @Test func deletingEverythingRestoresDefaults() throws {
        let tag = Tag(name: "Eigener")
        context.insert(tag)
        add("A", sources: [source("Eigene")], tags: [tag])
        try context.deleteCollection()
        #expect(try books().isEmpty)
        #expect(try tagNames() == [])
        #expect(try sourceNames() == ["Audible", "Lokale Datei"])
    }

    @Test func onlyTheExactWordConfirmsDeleting() {
        #expect(DeleteAllView.confirms(" LÖSCHEN "))
        #expect(!DeleteAllView.confirms("löschen"))
        #expect(!DeleteAllView.confirms(""))
    }
}

struct AppearanceAndImageTests {
    @Test func themeAccentsAreReadable() {
        func luminance(_ hex: UInt32) -> Double {
            let parts = [hex >> 16 & 0xFF, hex >> 8 & 0xFF, hex & 0xFF].map { value -> Double in
                let c = Double(value) / 255
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        for palette in AppTheme.allCases.compactMap(\.palette) {
            for surface in [palette.background, palette.row] {
                let values = [luminance(palette.accent), luminance(surface)].sorted()
                #expect((values[1] + 0.05) / (values[0] + 0.05) >= 4.5)
            }
        }
    }

    @Test func imageSearchBuildsQueryAndChecksAddresses() {
        #expect(ImageSearch.query(title: " Der Hobbit ", author: "Tolkien") == "Der Hobbit Tolkien Hörbuch")
        #expect(ImageSearch.query(title: "Der Hobbit", author: "") == "Der Hobbit Hörbuch")
        let url = ImageSearch.url(for: "Krähe & Wolf + 1").absoluteString
        #expect(url.hasPrefix("https://duckduckgo.com/?q=Kr%C3%A4he%20%26%20Wolf%20%2B%201&"))
        #expect(ImageSearch.imageURL("http://example.com/a.jpg")?.absoluteString == "https://example.com/a.jpg")
        #expect(ImageSearch.imageURL("data:image/png;base64,AAAA") != nil)
        #expect(ImageSearch.imageURL("data:text/html,x") == nil)
        #expect(ImageSearch.imageURL("file:///etc/hosts") == nil)
        #expect(ImageSearch.imageURL("blob:https://example.com/1") == nil)
    }

    @Test func transparentImagesGetWhiteBackground() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).pngData { _ in }
        let photo = try #require(PhotoProcessing.prepare(png)?.photo)
        let image = try #require(UIImage(data: photo)?.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixel[0] > 250)
    }

    @Test @MainActor func startBackgroundSurvivesRestartAndCanBeRemoved() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).jpegData(withCompressionQuality: 0.8) { _ in }
        let background = StartBackground(directory: folder)
        #expect(background.image == nil)
        try background.set(image)
        #expect(StartBackground(directory: folder).image != nil)
        #expect(throws: (any Error).self) { try background.set(Data("kein Bild".utf8)) }
        #expect(background.image != nil)
        try background.remove()
        #expect(StartBackground(directory: folder).image == nil)
    }
}

@MainActor
struct ImportExportTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws { container = try .sammlung(inMemory: true) }

    private func all() throws -> [Book] { try context.fetch(FetchDescriptor<Book>()) }
    private func load(_ text: String) throws -> CSVImport { try CSVImport(data: Data(text.utf8), fileName: "test.csv") }

    private func importFile(_ file: CSVImport, mode: ImportMode = .merge) throws -> ImportSummary {
        let result = file.result()
        return try context.importEntries(result.entries, notes: file.notes, mode: mode, photos: file.loadPhotos(result.photoNames))
    }

    private func jpeg(_ color: UIColor, side: CGFloat = 300) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
            .jpegData(withCompressionQuality: 0.8) { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            }
    }

    @Test func readsAllColumnsInAnyOrder() throws {
        let file = try load("Tabelle 1\nTags,Titel,Gelesen am,Reihe,Quelle,Genre,Autor\n\"Favorit, Neu, neu\",Der Hobbit,17.12.2026,Mittelerde,\"Audible, Lokale Datei, audible\",Fantasy,J. R. R. Tolkien\n")
        let entry = try #require(file.result().entries.first)
        #expect(entry.title == "Der Hobbit")
        #expect(entry.values == [.author: "J. R. R. Tolkien", .series: "Mittelerde", .category: "Fantasy"])
        #expect(entry.sources == ["Audible", "Lokale Datei"])
        #expect(entry.tags == ["Favorit", "Neu"])
        let parts = Calendar.current.dateComponents([.day, .month, .year], from: try #require(entry.readDate))
        #expect([parts.day, parts.month, parts.year] == [17, 12, 2026])
    }

    @Test func reportsUnreadableCells() throws {
        let result = try load("Titel;Gelesen am\nA;irgendwann\n;1.1.2026\n").result()
        #expect(result.entries == [ImportEntry(title: "A")])
        #expect(result.unreadableDates == 1)
        #expect(result.skippedRows == 1)
    }

    @Test func readsStatusFromBothColumns() throws {
        let result = try load("Titel;Status;Gelesen am\nA;Gehört;\nB;zu hören;\nC;;Ja\nD;;nein\nE;zu hören;1.2.2026\nF;halb;\nG;;\n").result()
        #expect(result.entries.map(\.status) == [.heard, .toHear, .heard, .toHear, .heard, nil, nil])
        #expect(result.unreadableStatuses == 1)
        #expect(result.unreadableDates == 0)
    }

    @Test(arguments: ["Gehört am", "Gehört", "Gelesen am", "Gelesen"])
    func recognizesNewAndOldDateColumn(_ header: String) throws {
        let entries = try load("Titel;\(header)\nA;1.2.2026\nB;Ja\n").result().entries
        #expect(entries.map(\.readDate) == [CSVImport.date(from: "01.02.2026"), nil])
        #expect(entries.map(\.status) == [.heard, .heard])
    }

    @Test func importChangesStatusOnlyWhenGiven() throws {
        #expect(try importFile(load("Titel;Gelesen\nA;Ja\nB;\n")) == ImportSummary(added: 2))
        #expect(try all().filter { $0.status == .heard }.map(\.title) == ["A"])
        #expect(try all().allSatisfy { $0.readDate == nil })
        #expect(try importFile(load("Titel;Gelesen\nA;\nB;\n")) == ImportSummary(unchanged: 2))
        #expect(try all().first { $0.title == "B" }?.status == nil)
        #expect(try importFile(load("Titel;Status\nA;zu hören\nB;gehört\n")) == ImportSummary(updated: 2))
        #expect(try all().first { $0.title == "A" }?.status == .toHear)
        #expect(try all().filter { $0.status == .heard }.map(\.title) == ["B"])
    }

    @Test func emptyCellsKeepExistingValues() throws {
        #expect(try importFile(load("Titel;Autor;Gelesen am;Tags\nA;X;1.2.2026;Alt\n")) == ImportSummary(added: 1))
        #expect(try importFile(load("Titel;Autor;Gelesen am;Tags;Serie\na;;;;Eins\n")) == ImportSummary(updated: 1))
        let book = try #require(try all().first)
        #expect([book.title, book.author, book.series] == ["A", "X", "Eins"])
        #expect(book.readDate == CSVImport.date(from: "01.02.2026"))
        #expect(book.tagNames == ["Alt"])
    }

    @Test func mergeIsRepeatableAndAppendIsNot() throws {
        let file = try load("Titel;Tags\nA;Neu\nA;Neu\nB;neu\n")
        #expect(try importFile(file) == ImportSummary(added: 3))
        #expect(try importFile(file) == ImportSummary(unchanged: 3))
        #expect(try importFile(file, mode: .append) == ImportSummary(added: 3))
        #expect(try context.fetch(FetchDescriptor<Tag>()).map(\.name) == ["Neu"])
    }

    @Test func sameTitleByDifferentAuthorsStaysSeparate() throws {
        let file = try load("Titel;Autor;Serie\nDas Spiel;Stephen King;\nDas Spiel;Andere Person;Eins\n")
        #expect(try importFile(file) == ImportSummary(added: 2))
        #expect(try importFile(file) == ImportSummary(unchanged: 2))
        #expect(try importFile(load("Titel;Autor;Serie\ndas spiel;andere person;Zwei\n")) == ImportSummary(updated: 1))
        #expect(try all().first { $0.author == "Stephen King" }?.series == "")
        #expect(try importFile(load("Titel;Autor\nDas Spiel;Dritte Person\n")) == ImportSummary(added: 1))
    }

    @Test func missingAuthorIsFilledIn() throws {
        #expect(try importFile(load("Titel;Tags\nA;Neu\n")) == ImportSummary(added: 1))
        #expect(try importFile(load("Titel;Autor\nA;X\n")) == ImportSummary(updated: 1))
        #expect(try all().map(\.author) == ["X"])
    }

    @Test func importReusesExistingSourcesAndAddsNewOnes() throws {
        context.insert(BookSource(name: "Audible"))
        #expect(try importFile(load("Titel;Quelle\nA;audible\nB;NAS, Audible\n")) == ImportSummary(added: 2))
        #expect(try context.fetch(FetchDescriptor<BookSource>()).map(\.name).sorted() == ["Audible", "NAS"])
        // Die Reihenfolge zählt nicht, eine leere Zelle ändert nichts, andere Werte ersetzen die alten.
        #expect(try importFile(load("Titel;Quelle\nA;\nB;\"Audible; NAS\"\n")) == ImportSummary(unchanged: 2))
        #expect(try importFile(load("Titel;Quelle\nB;CD\n")) == ImportSummary(updated: 1))
        #expect(try all().first { $0.title == "B" }?.sourceNames == ["CD"])
    }

    @Test func archiveRestoresEverything() throws {
        let red = jpeg(.red), wallpaper = jpeg(.green)
        let tag = Tag(name: "Favorit")
        context.insert(tag)
        let book = Book(title: "Krähe / \"Alt\"; neu")
        context.insert(book)
        book.author = "King, Stephen"
        book.series = "Eins; Zwei"
        book.category = "Krimi"
        book.readDate = CSVImport.date(from: "17.12.2026")
        book.photo = red
        book.tags = [tag]
        let sources = ["Lokale Datei", "Audible"].map(BookSource.init(name:))
        sources.forEach(context.insert)
        book.sources = sources
        let heard = Book(title: "Ohne Datum")
        context.insert(heard)
        heard.status = .heard
        let toHear = Book(title: "Zu hören")
        context.insert(toHear)
        toHear.status = .toHear
        context.insert(Book(title: "Ohne"))
        try context.save()

        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: url) }
        var settings = AppearanceSettings(rows: [])
        settings.theme = .frost
        try CollectionArchive.write(books: all(), settings: settings, background: wallpaper, to: url)

        let file = try CSVImport(data: Data(contentsOf: url), fileName: "x.zip")
        #expect(file.settings == settings)
        #expect(file.archive?.background == wallpaper)
        #expect(file.result().missingPhotos == 0)
        #expect(try importFile(file) == ImportSummary(unchanged: 4))

        try context.deleteCollection()
        #expect(try importFile(file) == ImportSummary(added: 4))
        #expect(try all().first { $0.title == "Ohne Datum" }?.status == .heard)
        #expect(try all().first { $0.title == "Zu hören" }?.status == .toHear)
        #expect(try all().first { $0.title == "Ohne" }?.status == nil)
        let restored = try #require(try all().first { $0.photo != nil })
        #expect(restored.status == .heard)
        #expect(restored.title == "Krähe / \"Alt\"; neu")
        #expect(BookField.allCases.map { $0.values(of: restored) } == [["King, Stephen"], ["Eins; Zwei"], ["Krimi"], ["Audible", "Lokale Datei"]])
        #expect(restored.readDate == CSVImport.date(from: "17.12.2026"))
        #expect(restored.tagNames == ["Favorit"])
        #expect(restored.photo == red)
        #expect(restored.thumbnail != nil)
    }

    private func archive() throws -> CSVImport {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: url) }
        try CollectionArchive.write(books: all(), settings: AppearanceSettings(rows: []), background: nil, to: url)
        return try CSVImport(data: Data(contentsOf: url), fileName: "x.zip")
    }

    @Test func archiveRestoresNotes() throws {
        let book = Book(title: "Der Hobbit", author: "Tolkien")
        context.insert(book)
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        for note in [BookNote(title: "Rezension", text: "Gut; \"sehr\"\nSiehe www.example.com", link: "https://example.com/a?b=1,2", createdAt: created),
                     BookNote(text: "Nur Text", createdAt: created.addingTimeInterval(60))] {
            context.insert(note)
            note.book = book
        }
        try context.save()

        let file = try archive()
        #expect(file.notes.count == 2)
        #expect(file.skippedNotes == 0)
        #expect(file.result().entries.count == 1)
        #expect(try importFile(file) == ImportSummary(unchanged: 1))

        try context.deleteCollection()
        #expect(try context.fetchCount(FetchDescriptor<BookNote>()) == 0)
        #expect(try importFile(file) == ImportSummary(added: 1, addedNotes: 2))
        let notes = try #require(try all().first).sortedNotes
        #expect(notes.map(\.title) == ["", "Rezension"])
        #expect(notes.last?.text == "Gut; \"sehr\"\nSiehe www.example.com")
        #expect(notes.last?.link == "https://example.com/a?b=1,2")
        #expect(notes.last?.createdAt == created)
    }

    @Test func notesGoToTheBookOfTheRightAuthor() throws {
        for author in ["X", "Y"] {
            let book = Book(title: "A", author: author), note = BookNote(title: "Notiz \(author)")
            context.insert(book)
            context.insert(note)
            note.book = book
        }
        try context.save()
        let file = try archive()
        #expect(try importFile(file) == ImportSummary(unchanged: 2))
        try context.deleteCollection()
        #expect(try importFile(file) == ImportSummary(added: 2, addedNotes: 2))
        for book in try all() { #expect(book.sortedNotes.map(\.title) == ["Notiz \(book.author)"]) }
    }

    @Test func notesWithoutBookOrContentAreCounted() throws {
        let table = NoteTable.parse(Data("Hörbuch;Autor;Titel;Link;Text\nFremd;X;A;;\nFremd;X;;;\n;X;B;;\n".utf8))
        #expect(table.entries == [NoteEntry(book: "Fremd", author: "X", title: "A")])
        #expect(table.skipped == 2)
        #expect(try context.importEntries([], notes: table.entries, mode: .merge) == ImportSummary(orphanedNotes: 1))
    }

    @Test(arguments: [
        ("wikipedia.org/x", "https://wikipedia.org/x"), (" http://example.com ", "http://example.com"),
        ("https://example.com/ä", "https://example.com/%C3%A4"),
        ("", nil), ("kein link", nil), ("wort", nil), ("javascript:alert(1)", nil), ("file:///etc/hosts", nil), ("ftp://example.com", nil),
    ] as [(String, String?)])
    func acceptsOnlyWebLinks(_ text: String, _ expected: String?) {
        #expect(WebLink.url(from: text)?.absoluteString == expected)
    }

    @Test func addressesInTextBecomeLinks() {
        let links = WebLink.linked("Siehe https://example.com/a und mail@example.com.").runs.compactMap(\.link)
        #expect(links.map(\.absoluteString) == ["https://example.com/a"])
    }

    @Test func deletingABookDeletesItsNotes() throws {
        for name in ["A", "B"] {
            let book = Book(title: name), note = BookNote(title: name)
            context.insert(book)
            context.insert(note)
            note.book = book
        }
        try context.save()
        try all().filter { $0.title == "A" }.forEach(context.delete)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<BookNote>()).map(\.title) == ["B"])
    }

    @Test func csvWithoutPhotosHasNoPhotoColumn() throws {
        context.insert(Book(title: "A"))
        let file = try CSVImport(data: CSVExport(books: all()).data, fileName: "x.csv")
        #expect(file.columns[.photo] == nil)
        #expect(file.result().entries == [ImportEntry(title: "A")])
    }

    @Test func damagedArchivesAreRejected() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: url) }
        var writer = try ZipWriter(url: url)
        try writer.add("notiz.txt", Data("hallo".utf8))
        try writer.finish()
        let zip = try Data(contentsOf: url)
        #expect(try ZipArchive(data: zip).contents(of: "notiz.txt") == Data("hallo".utf8))
        #expect(throws: CSVImport.ImportError.noTable) { try CSVImport(data: zip, fileName: "x.zip") }
        #expect(throws: ZipError.damaged) { try CSVImport(data: zip.prefix(40), fileName: "x.zip") }
        var changed = zip
        changed[40] ^= 0xFF
        #expect(throws: ZipError.damaged) { try ZipArchive(data: changed).contents(of: "notiz.txt") }
    }

    /// Mit dem macOS-Werkzeug `ditto` gepackt: komprimiert, mit Oberordner und __MACOSX-Dateien.
    @Test func archiveRepackedOnTheMacWorks() throws {
        let file = try CSVImport(data: try #require(Data(base64Encoded: Self.macZip)), fileName: "x.zip")
        #expect(file.result().entries.map(\.title) == ["Krähe"])
        #expect(try importFile(file) == ImportSummary(added: 1))
        #expect(try all().first?.photo != nil)
    }

    private static let macZip = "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"
}
