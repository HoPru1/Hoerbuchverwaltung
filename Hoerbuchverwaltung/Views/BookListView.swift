import SwiftData
import SwiftUI

enum ListLayout: String, CaseIterable, Identifiable {
    case list, grid
    var id: Self { self }
    var title: String { self == .list ? "Liste" : "Raster" }
    var systemImage: String { self == .list ? "list.bullet" : "square.grid.2x2" }
}

/// Startseite: die ganze Sammlung als Liste oder Raster, mit Suche, Filter und Gruppen.
struct BookListView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.appTheme) private var theme
    @Query private var books: [Book]

    @AppStorage("list.layout") private var layout = ListLayout.list
    @AppStorage("list.grouping") private var grouping: BookField?

    /// Öffnet die Einstellungen, dort liegt der Import.
    let onImport: () -> Void

    @State private var path: [Book] = []
    @State private var filter = BookFilter()
    @State private var showsNewBook = false
    @State private var bookToDelete: Book?
    @State private var message: Message?
    @State private var background = StartBackground.shared

    var body: some View {
        let filtered = filter.apply(to: books)
        // Ohne eigene Gruppierung steht die Liste nach Anfangsbuchstaben, damit die Leiste Ziele hat.
        let groups = layout == .list && grouping == nil ? filtered.groupedByLetter() : filtered.grouped(by: grouping)
        NavigationStack(path: $path) {
            Group {
                switch layout {
                case .list: list(groups)
                case .grid: grid(groups)
                }
            }
            .overlay { if groups.isEmpty { emptyState } }
            .navigationTitle("Hörbücher")
            .toolbarTitleDisplayMode(background.image == nil ? .automatic : .inline)
            .searchable(text: $filter.searchText, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Titel, Autor, Serie, Tag …")
            .autocorrectionDisabled()
            .toolbar { toolbar }
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book) { path.removeAll() }
            }
        }
        .sheet(isPresented: $showsNewBook) {
            BookEditor(book: nil, defaults: filter, allBooks: books)
        }
        .confirmationDialog("„\(bookToDelete?.title ?? "")“ löschen?", isPresented: $bookToDelete.isPresent,
                            titleVisibility: .visible, presenting: bookToDelete) { book in
            Button("Löschen", role: .destructive) { delete(book) }
        } message: { _ in
            Text("Auch die Notizen dieses Hörbuchs werden gelöscht.")
        }
        .alert(message?.title ?? "", isPresented: $message.isPresent, presenting: message) { _ in
            Button("OK") {}
        } message: { Text($0.text) }
        .onChange(of: filter.pruned(for: books)) { _, pruned in
            if pruned != filter { filter = pruned }
        }
    }

    // MARK: Liste und Raster

    private func list(_ groups: [BookGroup]) -> some View {
        // Jeder Buchstabe steht einmal in der Leiste und führt zur ersten passenden Gruppe.
        let indexTargets = Dictionary(groups.map { ($0.indexLetter, $0.id) }) { first, _ in first }
        return ThemedList(image: background.image) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.books) { book in
                        NavigationLink(value: book) { BookRow(book: book) }
                            .swipeActions(allowsFullSwipe: false) { deleteButton(book) }
                    }
                } header: {
                    if let title = group.title { header(title, count: group.books.count) }
                }
                .indexLetter(indexTargets[group.indexLetter] == group.id ? group.indexLetter : nil)
            }
        }
        .letterIndex(isVisible: indexTargets.count > 1)
    }

    private func grid(_ groups: [BookGroup]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 14, alignment: .top)], spacing: 14) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.books) { book in
                            NavigationLink(value: book) { BookTile(book: book) }
                                .buttonStyle(.plain)
                                .contextMenu { deleteButton(book) }
                        }
                    } header: {
                        if let title = group.title {
                            header(title, count: group.books.count)
                                .font(.headline)
                                .padding(.top, 8)
                        }
                    }
                }
            }
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .themedBackground(theme, image: background.image)
        // Anders als eine Liste hat das Raster im Thema „Standard“ keinen eigenen Hintergrund.
        .background(Color(.systemGroupedBackground))
    }

    private func header(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(count, format: .number).monospacedDigit()
        }
        .textCase(nil)
        .padding(.horizontal, background.image == nil ? 0 : 12)
        .padding(.vertical, background.image == nil ? 0 : 6)
        .background { if background.image != nil { Capsule().fill(.regularMaterial) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(count == 1 ? "1 Hörbuch" : "\(count) Hörbücher")")
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var emptyState: some View {
        Group {
            if books.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine Hörbücher", systemImage: "headphones")
                } description: {
                    Text("Lege dein erstes Hörbuch an oder importiere deine Sammlung in den Einstellungen.")
                } actions: {
                    Button("Hörbuch anlegen") { showsNewBook = true }.buttonStyle(.borderedProminent)
                    Button("Importieren …", action: onImport)
                }
            } else {
                ContentUnavailableView {
                    Label("Keine Treffer", systemImage: "magnifyingglass")
                } actions: {
                    if filter.isFiltering { Button("Filter zurücksetzen") { filter.reset() } }
                }
            }
        }
        .background { if background.image != nil { Rectangle().fill(.regularMaterial).ignoresSafeArea() } }
    }

    // MARK: Symbolleiste

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if background.image != nil {
            ToolbarItem(placement: .principal) {
                Text("Hörbücher")
                    .font(.title3.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background { CardBackground() }
                    .accessibilityAddTraits(.isHeader)
            }
        }
        ToolbarItem(placement: .topBarTrailing) { viewMenu }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Hörbuch anlegen", systemImage: "plus") { showsNewBook = true }
        }
    }

    private var viewMenu: some View {
        Menu("Ansicht und Filter", systemImage: filter.isFiltering
            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
            Picker("Ansicht", selection: $layout) {
                ForEach(ListLayout.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
            }
            Picker("Gruppieren", selection: $grouping) {
                Text("Keine Gruppen").tag(BookField?.none)
                ForEach(BookField.allCases) { Text($0.title).tag(BookField?.some($0)) }
            }
            .pickerStyle(.menu)
            Section("Filter") {
                ForEach(BookField.allCases) { field in
                    Picker(field.title, selection: $filter.values[field]) {
                        Text("Alle").tag(String?.none)
                        ForEach(books.distinctValues(field), id: \.self) { value in
                            Text(value.isEmpty ? field.emptyTitle : value).tag(String?.some(value))
                        }
                    }
                    .pickerStyle(.menu)
                }
                Picker("Tag", selection: $filter.tag) {
                    Text("Alle").tag(String?.none)
                    ForEach(tagNames, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .pickerStyle(.menu)
                if filter.isFiltering {
                    Button("Filter zurücksetzen", systemImage: "xmark") { filter.reset() }
                }
            }
        }
    }

    private var tagNames: [String] { Set(books.flatMap(\.tagNames)).sorted(by: String.emptyLast) }

    private func deleteButton(_ book: Book) -> some View {
        // Ohne die Rolle „destructive“, denn sonst verschwindet die Zeile schon vor der Rückfrage.
        Button("Löschen", systemImage: "trash") { bookToDelete = book }.tint(.red)
    }

    private func delete(_ book: Book) {
        context.delete(book)
        do {
            try context.save()
        } catch {
            context.rollback()
            message = Message(title: "Löschen fehlgeschlagen", text: error.localizedDescription)
        }
    }
}

/// Die Buchstabenleiste gibt es ab iOS 26, ältere Systeme zeigen die Liste ohne sie.
private extension View {
    @ViewBuilder func letterIndex(isVisible: Bool) -> some View {
        if #available(iOS 26, *) { listSectionIndexVisibility(isVisible ? .visible : .hidden) } else { self }
    }
}

private extension Section where Parent: View, Content: View, Footer: View {
    @ViewBuilder func indexLetter(_ letter: String?) -> some View {
        if #available(iOS 26, *) { sectionIndexLabel(letter.map { Text($0) }) } else { self }
    }
}

struct BookRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 12) {
            Cover(data: book.thumbnail).frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).foregroundStyle(Color.primary)
                let details = ([book.author, book.series] + book.sourceNames + book.tagNames).filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.secondary)
                }
            }
        }
    }
}

private struct BookTile: View {
    @Environment(\.appTheme) private var theme
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { Cover(data: book.thumbnail) }
                .clipped()
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2, reservesSpace: true)
                Text(book.author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1, reservesSpace: true)
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.row ?? Color(.secondarySystemGroupedBackground))
        .clipShape(.rect(cornerRadius: 12))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Vorschaubild oder ein Bookcontroller als Platzhalter.
private struct Cover: View {
    let data: Data?

    var body: some View {
        if let data, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill().accessibilityHidden(true)
        } else {
            Rectangle()
                .fill(.quaternary)
                .overlay { Image(systemName: "headphones").font(.title2).foregroundStyle(.secondary) }
                .accessibilityHidden(true)
        }
    }
}
