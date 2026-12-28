import SwiftData
import SwiftUI

/// Seite „Fortschritt“: die gehörten und die zu hörenden Hörbücher in zwei Listen.
/// Hörbücher ohne Status stehen in keiner davon, nur ihre Anzahl wird genannt.
struct ProgressListView: View {
    @Environment(\.modelContext) private var context
    @Query private var books: [Book]

    @State private var path: [Book] = []
    @State private var status = ListeningStatus.heard
    @State private var searchText = ""
    @State private var message: Message?

    var body: some View {
        let heardCount = books.count { $0.status == .heard }
        let toHearCount = books.count { $0.status == .toHear }
        let withoutStatus = books.count - heardCount - toHearCount
        let shown = BookFilter(searchText: searchText).apply(to: books.filter { $0.status == status })
            .grouped(by: nil).flatMap(\.books)
        NavigationStack(path: $path) {
            ThemedList {
                Section {
                    ProgressView(value: Double(heardCount), total: Double(max(heardCount + toHearCount, 1))) {
                        Text("\(heardCount) von \(heardCount + toHearCount) gehört")
                    }
                    Picker("Status", selection: $status) {
                        Text("Gehört (\(heardCount))").tag(ListeningStatus.heard)
                        Text("Zu hören (\(toHearCount))").tag(ListeningStatus.toHear)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    if withoutStatus > 0 { Text("Ohne Status: \(withoutStatus)") }
                }
                Section {
                    ForEach(shown) { book in
                        NavigationLink(value: book) { BookRow(book: book) }
                            .swipeActions { statusButton(book) }
                            .contextMenu { statusButton(book) }
                    }
                    if shown.isEmpty {
                        Text(searchText.trimmed.isEmpty ? "Keine Hörbücher in dieser Liste" : "Keine Treffer")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Fortschritt")
            .searchable(text: $searchText, prompt: "Titel, Autor, Serie, Tag …")
            .autocorrectionDisabled()
            .navigationDestination(for: Book.self) { book in
                BookDetailView(book: book) { path.removeAll() }
            }
        }
        .alert(message?.title ?? "", isPresented: $message.isPresent, presenting: message) { _ in
            Button("OK") {}
        } message: { Text($0.text) }
    }

    /// Mit Datum geht es nur über „Bearbeiten“ zurück auf „zu hören“, damit kein Datum aus Versehen verloren geht.
    @ViewBuilder private func statusButton(_ book: Book) -> some View {
        if book.readDate == nil {
            let target: ListeningStatus = book.status == .heard ? .toHear : .heard
            Button(target.title, systemImage: target.systemImage) { set(target, for: book) }.tint(.accentColor)
        }
    }

    private func set(_ status: ListeningStatus, for book: Book) {
        book.status = status
        do {
            try context.save()
        } catch {
            context.rollback()
            message = Message(title: "Sichern fehlgeschlagen", text: error.localizedDescription)
        }
    }
}
