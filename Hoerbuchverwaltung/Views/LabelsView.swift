import SwiftData
import SwiftUI

/// Tags oder Quellen anlegen, umbenennen und löschen.
struct LabelsView<Item: BookLabel>: View {
    @Environment(\.modelContext) private var context
    @Query private var allItems: [Item]

    /// `nil` im Inneren heißt: neuer Eintrag.
    @State private var editing: Item??
    @State private var name = ""
    @State private var itemToDelete: Item?
    @State private var message: Message?

    private var wording: BookLabelWording { Item.wording }

    var body: some View {
        let items = allItems.sortedByName()
        ThemedList {
            ForEach(items) { item in
                Button {
                    name = item.name
                    editing = .some(item)
                } label: {
                    LabeledContent(item.name) {
                        let count = item.books?.count ?? 0
                        Text(count == 1 ? "1 Hörbuch" : "\(count) Hörbücher")
                    }
                    .foregroundStyle(Color.primary)
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Löschen", systemImage: "trash", role: .destructive) { itemToDelete = item }.tint(.red)
                }
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine \(wording.plural)", systemImage: wording.symbol)
                } description: {
                    Text(wording.hint)
                } actions: {
                    Button("\(wording.singular) anlegen", action: startNew).buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle(wording.plural)
        .toolbar {
            Button("\(wording.singular) anlegen", systemImage: "plus", action: startNew)
        }
        .alert(editingTitle, isPresented: Binding { editing != nil } set: { if !$0 { editing = nil } }) {
            TextField("Name", text: $name)
            Button("Abbrechen", role: .cancel) {}
            Button("Sichern", action: save)
        }
        .confirmationDialog(
            "„\(itemToDelete?.name ?? "")“ löschen?",
            isPresented: Binding { itemToDelete != nil } set: { if !$0 { itemToDelete = nil } },
            titleVisibility: .visible,
            presenting: itemToDelete
        ) { item in
            Button("Löschen", role: .destructive) { delete(item) }
        } message: { item in
            let count = item.books?.count ?? 0
            if count > 0 {
                Text("\(wording.definite) wird von \(count == 1 ? "einem Hörbuch" : "\(count) Hörbüchern") entfernt. Die Hörbücher selbst bleiben erhalten.")
            }
        }
        .alert(message?.title ?? "", isPresented: $message.isPresent, presenting: message) { _ in
            Button("OK") {}
        } message: { Text($0.text) }
    }

    private var editingTitle: String {
        if case .some(.some) = editing { return "\(wording.singular) umbenennen" }
        return wording.new
    }

    private func startNew() {
        name = ""
        editing = .some(nil)
    }

    private func save() {
        guard let target = editing else { return }
        let newName = name.trimmed
        guard !newName.isEmpty else { return }
        guard BookLabelName.isValid(newName) else {
            message = Message(title: "Name nicht möglich",
                              text: "Komma und Semikolon trennen beim Import und Export mehrere \(wording.plural) und dürfen deshalb nicht im Namen stehen.")
            return
        }
        let duplicate = allItems.contains {
            $0.persistentModelID != target?.persistentModelID
                && $0.name.compare(newName, options: .caseInsensitive) == .orderedSame
        }
        if duplicate {
            message = Message(title: "\(wording.singular) gibt es schon",
                              text: "Es gibt bereits \(wording.indefinite) „\(newName)“.")
            return
        }
        if let item = target {
            guard (try? context.stillContains(item)) == true else {
                message = Message(title: "Umbenennen nicht möglich",
                                  text: "\(wording.definite) wurde inzwischen auf einem anderen Gerät gelöscht.")
                return
            }
            item.name = newName
        } else {
            context.insert(Item(name: newName))
        }
        persist()
    }

    private func delete(_ item: Item) {
        context.delete(item)
        persist()
    }

    private func persist() {
        do {
            try context.save()
        } catch {
            context.rollback()
            message = Message(title: "Sichern fehlgeschlagen", text: error.localizedDescription)
        }
    }
}

/// Mehrfachauswahl der Tags oder Quellen für ein Hörbuch.
struct LabelPickerView<Item: BookLabel>: View {
    /// Namen der gewählten Einträge.
    @Binding var selection: [String]
    @Query private var allItems: [Item]

    var body: some View {
        let items = allItems.sortedByName()
        ThemedList { ForEach(items) { item in
            let isSelected = selection.contains(item.name)
            Button {
                if isSelected {
                    selection.removeAll { $0 == item.name }
                } else {
                    selection = (selection + [item.name]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                }
            } label: {
                HStack {
                    Text(item.name).foregroundStyle(Color.primary)
                    Spacer()
                    if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .contentShape(.rect)
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("Noch keine \(Item.wording.plural)", systemImage: Item.wording.symbol,
                                       description: Text("\(Item.wording.plural) legst du in den Einstellungen unter „\(Item.wording.plural)“ an."))
            }
        }
        .navigationTitle(Item.wording.plural)
    }
}
