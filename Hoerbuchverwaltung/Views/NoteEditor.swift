import SwiftData
import SwiftUI

/// Eine Notiz anlegen oder ändern.
struct NoteEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let book: Book
    let note: BookNote?
    private let bookTitle: String

    @State private var title: String
    @State private var link: String
    @State private var text: String
    @State private var errorText: String?

    init(book: Book, note: BookNote?) {
        self.book = book
        self.note = note
        bookTitle = book.title
        _title = State(initialValue: note?.title ?? "")
        _link = State(initialValue: note?.link ?? "")
        _text = State(initialValue: note?.text ?? "")
    }

    private var linkIsValid: Bool { link.trimmed.isEmpty || WebLink.url(from: link) != nil }
    private var isEmpty: Bool { (title + link + text).trimmed.isEmpty }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section(bookTitle) {
                    TextField("Titel, z. B. Rezension", text: $title)
                }
                Section {
                    TextField("https://…", text: $link)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Link")
                } footer: {
                    if !linkIsValid { Text("Bitte eine Webadresse wie wikipedia.org eingeben.").foregroundStyle(.red) }
                }
                Section {
                    TextField("Text", text: $text, axis: .vertical).lineLimit(6...20)
                } header: {
                    Text("Text")
                } footer: {
                    Text("Webadressen im Text lassen sich später ebenfalls antippen.")
                }
            }
            .navigationTitle(note == nil ? "Neue Notiz" : "Notiz ändern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save).disabled(isEmpty || !linkIsValid)
                }
            }
            .alert("Sichern fehlgeschlagen", isPresented: $errorText.isPresent) {
                Button("OK") {}
            } message: { Text(errorText ?? "") }
        }
    }

    private func save() {
        do {
            guard try context.stillContains(book), try note.map({ try context.stillContains($0) }) ?? true else {
                errorText = "Das Hörbuch oder die Notiz wurde inzwischen auf einem anderen Gerät gelöscht."
                return
            }
        } catch {
            errorText = error.localizedDescription
            return
        }
        let target: BookNote
        if let note {
            target = note
        } else {
            target = BookNote()
            context.insert(target)
            target.book = book
        }
        target.title = title.trimmed
        target.link = WebLink.url(from: link)?.absoluteString ?? ""
        target.text = text.trimmed
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            errorText = error.localizedDescription
        }
    }
}

struct NoteRow: View {
    let note: BookNote
    let onEdit: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if !note.title.isEmpty { Text(note.title).font(.headline) }
                if let url = note.url {
                    Link(destination: url) {
                        Label(WebLink.displayName(url), systemImage: "link").lineLimit(1)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint("Öffnet die Webseite")
                }
                if !note.text.isEmpty { Text(WebLink.linked(note.text)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Eigene Taste, weil ein Tipp auf die Zeile die Links verdecken würde.
            Button("Notiz ändern", systemImage: "pencil", action: onEdit)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}
