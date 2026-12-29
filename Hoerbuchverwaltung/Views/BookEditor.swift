import PhotosUI
import SwiftData
import SwiftUI

struct BookEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let book: Book?
    let allBooks: [Book]
    let onDelete: () -> Void

    @State private var title: String
    @State private var author: String
    @State private var series: String
    @State private var category: String
    @State private var status: ListeningStatus?
    @State private var readDate: Date?
    @State private var photo: Data?
    @State private var thumbnail: Data?
    // Namen statt Einträge: Der Sync kann einen Eintrag ersetzen, während der Editor offen ist.
    @State private var selectedTags: [String]
    @State private var selectedSources: [String]
    @State private var photoItem: PhotosPickerItem?
    @State private var loadsPhoto = false
    @State private var searchesImage = false
    @State private var confirmsDeletion = false
    @State private var errorText: String?
    @FocusState private var titleIsFocused: Bool

    /// Neue Hörbücher übernehmen die Werte des aktiven Filters.
    init(book: Book?, defaults: BookFilter, allBooks: [Book], onDelete: @escaping () -> Void = {}) {
        self.book = book
        self.allBooks = allBooks
        self.onDelete = onDelete
        func start(_ field: BookField, _ path: KeyPath<Book, String>) -> String {
            book?[keyPath: path] ?? defaults.values[field] ?? ""
        }
        _title = State(initialValue: book?.title ?? "")
        _author = State(initialValue: start(.author, \.author))
        _series = State(initialValue: start(.series, \.series))
        _category = State(initialValue: start(.category, \.category))
        _status = State(initialValue: book?.status)
        _readDate = State(initialValue: book?.readDate)
        _photo = State(initialValue: book?.photo)
        _thumbnail = State(initialValue: book?.thumbnail)
        _selectedTags = State(initialValue: book?.tagNames ?? [])
        _selectedSources = State(initialValue: book?.sourceNames ?? [defaults.values[.source] ?? ""].filter { !$0.isEmpty })
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in ThemedForm {
                photoSection
                Section("Titel") { TextField("Titel", text: $title).focused($titleIsFocused) }
                field(.author, $author, proxy)
                field(.series, $series, proxy)
                field(.category, $category, proxy)
                labelSection(BookSource.self, $selectedSources)
                labelSection(Tag.self, $selectedTags)
                Section("Status") {
                    Picker("Status", selection: $status) {
                        ForEach(ListeningStatus.allCases) { Text($0.title).tag(ListeningStatus?.some($0)) }
                        Text("Leer").tag(ListeningStatus?.none)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: status) { _, new in
                        if new == .heard && readDate == nil { readDate = .now }
                    }
                    if status == .heard { readDateRow }
                }
                if book != nil {
                    Section {
                        Button("Hörbuch löschen", role: .destructive) { confirmsDeletion = true }
                            .confirmationDialog("„\(title)“ löschen?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
                                Button("Löschen", role: .destructive, action: delete)
                            } message: {
                                Text("Auch die Notizen dieses Hörbuchs werden gelöscht.")
                            }
                    }
                }
            } }
            .navigationTitle(book == nil ? "Neues Hörbuch" : "Bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save).disabled(title.trimmed.isEmpty || loadsPhoto)
                }
            }
            .alert("Fehler", isPresented: $errorText.isPresent) {
                Button("OK") {}
            } message: { Text(errorText ?? "") }
            .sheet(isPresented: $searchesImage) {
                ImageSearchView(query: imageQuery) { result in
                    photo = result.photo
                    thumbnail = result.thumbnail
                    photoItem = nil
                }
            }
            .onChange(of: photoItem) { _, newItem in loadPhoto(newItem) }
            .onAppear { if book == nil { titleIsFocused = true } }
        }
    }

    private var imageQuery: String { ImageSearch.query(title: title, author: author) }

    private func field(_ field: BookField, _ text: Binding<String>, _ proxy: ScrollViewProxy) -> some View {
        let values = field.suggestions(in: allBooks)
        return Section(field.title) {
            SuggestionField(title: field.title, text: text, suggestions: values, completions: values, scrollProxy: proxy)
        }
    }

    private func labelSection<Item: BookLabel>(_ type: Item.Type, _ selection: Binding<[String]>) -> some View {
        Section(Item.wording.plural) {
            NavigationLink {
                LabelPickerView<Item>(selection: selection)
            } label: {
                if selection.wrappedValue.isEmpty {
                    Text("Keine \(Item.wording.plural)").foregroundStyle(.secondary)
                } else {
                    Text(selection.wrappedValue.joined(separator: ", "))
                }
            }
        }
    }

    private var photoSection: some View {
        Section {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 260)
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityLabel("Foto")
            } else if loadsPhoto {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            }
            Button("Bild im Internet suchen", systemImage: "globe") { searchesImage = true }
                .disabled(title.trimmed.isEmpty || loadsPhoto)
            let pickerTitle = photo == nil ? "Aus Fotomediathek wählen" : "Anderes Foto aus Mediathek"
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(pickerTitle, systemImage: "photo")
            }
            if photo != nil {
                Button("Foto entfernen", systemImage: "trash", role: .destructive) {
                    photo = nil
                    thumbnail = nil
                    photoItem = nil
                }
            }
        }
    }

    @ViewBuilder private var readDateRow: some View {
        if let date = readDate {
            HStack {
                DatePicker("Gehört am", selection: Binding { date } set: { readDate = $0 },
                           in: ...max(date, .now), displayedComponents: .date)
                Button("Datum entfernen", systemImage: "xmark.circle.fill") { readDate = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
        } else {
            LabeledContent("Gehört am") {
                Button("Datum wählen") { readDate = .now }
            }
        }
    }

    private func loadPhoto(_ pickerItem: PhotosPickerItem?) {
        guard let pickerItem else { return }
        loadsPhoto = true
        Task {
            defer { loadsPhoto = false }
            do {
                guard let data = try await pickerItem.loadTransferable(type: Data.self) else { return }
                let result = await Task.detached(priority: .userInitiated) { PhotoProcessing.prepare(data) }.value
                guard let result else {
                    errorText = "Das Foto konnte nicht gelesen werden."
                    return
                }
                photo = result.photo
                thumbnail = result.thumbnail
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func save() {
        let target: Book, tags: [Tag], sources: [BookSource]
        do {
            if let book, try !context.stillContains(book) {
                errorText = "Das Hörbuch wurde inzwischen auf einem anderen Gerät gelöscht."
                return
            }
            tags = try context.labels(named: selectedTags)
            sources = try context.labels(named: selectedSources)
        } catch {
            errorText = error.localizedDescription
            return
        }
        if let book {
            target = book
        } else {
            target = Book(title: "")
            context.insert(target)
        }
        target.title = title.trimmed
        target.author = author.trimmed
        target.series = series.trimmed
        target.category = category.trimmed
        target.readDate = readDate.map { Calendar.current.startOfDay(for: $0) }
        // Nach dem Datum, denn „zu hören“ und „leer“ entfernen es.
        target.status = status
        if target.photo != photo { target.photo = photo }
        if target.thumbnail != thumbnail { target.thumbnail = thumbnail }
        target.tags = tags
        target.sources = sources
        persist()
    }

    private func delete() {
        if let book { context.delete(book) }
        if persist() { onDelete() }
    }

    @discardableResult private func persist() -> Bool {
        do {
            try context.save()
            dismiss()
            return true
        } catch {
            context.rollback()
            errorText = error.localizedDescription
            return false
        }
    }
}

/// Textfeld mit Menü der schon benutzten Werte, damit keine Schreibvarianten entstehen.
struct SuggestionField: View {
    let title: String
    @Binding var text: String
    let suggestions: [String]
    /// Werte, die beim Tippen als Vervollständigung unter dem Feld erscheinen.
    var completions: [String] = []
    /// Scrollt das Feld beim Tippen nach oben, damit die Vorschläge sichtbar sind.
    var scrollProxy: ScrollViewProxy?
    @FocusState private var isFocused: Bool

    var body: some View {
        let values = suggestions.filter { !$0.isEmpty }
        let matches = isFocused ? completions.completions(for: text) : []
        HStack {
            TextField(title, text: $text).autocorrectionDisabled().focused($isFocused)
            if !values.isEmpty {
                Menu {
                    ForEach(values, id: \.self) { value in
                        Button(value) { text = value }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .accessibilityLabel("\(title) auswählen")
                }
            }
        }
        .id(title)
        .onChange(of: matches) { _, new in
            // Sonst liegen die Vorschläge hinter der Tastatur.
            if !new.isEmpty { withAnimation { scrollProxy?.scrollTo(title, anchor: UnitPoint(x: 0.5, y: 0.15)) } }
        }
        ForEach(matches, id: \.self) { value in
            Button {
                text = value
                isFocused = false
            } label: {
                Label(value, systemImage: "text.badge.checkmark")
            }
        }
    }
}
