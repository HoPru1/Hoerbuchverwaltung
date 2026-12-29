import SwiftData
import SwiftUI

/// Alle Angaben zu einem Hörbuch. Leere Felder werden weggelassen.
struct BookDetailView: View {
    @Environment(\.modelContext) private var context
    @Query private var allBooks: [Book]
    @State private var showsEditor = false
    @State private var showsNewNote = false
    @State private var editedNote: BookNote?
    @State private var message: Message?

    let book: Book
    let onDelete: () -> Void

    var body: some View {
        // Ein gelöschtes Hörbuch hat keinen Kontext mehr und darf nicht gelesen werden,
        // solange die Seite noch ausgeblendet wird.
        if book.modelContext != nil, allBooks.contains(where: { $0.persistentModelID == book.persistentModelID }) {
            content
        } else {
            // Auch wenn das Hörbuch in einem anderen Tab oder auf einem anderen Gerät gelöscht wurde, geht es zurück zur Übersicht.
            Color.clear.onAppear(perform: onDelete)
        }
    }

    private var content: some View {
        ThemedForm {
            if let photo = book.photo, let image = UIImage(data: photo) {
                Section {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 340)
                        .clipShape(.rect(cornerRadius: 12))
                        .accessibilityLabel("Bild von \(book.title)")
                }
            }
            Section {
                Text(book.title).font(.title2.bold())
                row("Autor", book.author)
                row("Serie", book.series)
                row("Kategorie", book.category)
                row("Quelle", book.sourceNames.joined(separator: ", "))
                row("Tags", book.tagNames.joined(separator: ", "))
                row("Status", book.status?.title ?? "")
                row("Gehört am", book.readDate?.formatted(date: .long, time: .omitted) ?? "")
            }
            noteSection
        }
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Bearbeiten") { showsEditor = true } }
        .sheet(isPresented: $showsEditor) {
            BookEditor(book: book, defaults: BookFilter(), allBooks: allBooks, onDelete: onDelete)
        }
        .sheet(isPresented: $showsNewNote) { NoteEditor(book: book, note: nil) }
        .sheet(item: $editedNote) { NoteEditor(book: book, note: $0) }
        .alert(message?.title ?? "", isPresented: $message.isPresent, presenting: message) { _ in
            Button("OK") {}
        } message: { Text($0.text) }
    }

    private var noteSection: some View {
        Section("Notizen") {
            Button("Notiz hinzufügen", systemImage: "square.and.pencil") { showsNewNote = true }
            ForEach(book.sortedNotes) { note in
                NoteRow(note: note) { editedNote = note }
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Löschen", systemImage: "trash", role: .destructive) { delete(note) }.tint(.red)
                    }
            }
        }
    }

    private func delete(_ model: some PersistentModel) {
        context.delete(model)
        do {
            try context.save()
        } catch {
            context.rollback()
            message = Message(title: "Löschen fehlgeschlagen", text: error.localizedDescription)
        }
    }

    @ViewBuilder private func row(_ title: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(title, value: value) }
    }
}
