import SwiftData
import SwiftUI

/// Sicherheitsabfrage vor dem Löschen der ganzen Sammlung: Erst das richtige Wort gibt die Taste frei.
struct DeleteAllView: View {
    static let word = "LÖSCHEN"

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [Book]

    let onFinish: (String) -> Void

    @State private var input = ""
    @State private var error: String?
    @FocusState private var isFocused: Bool

    static func confirms(_ input: String) -> Bool { input.trimmed == word }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    Label {
                        Text("Alle Hörbücher (\(items.count)) mit ihren Bildern und Notizen sowie alle eigenen Tags und Quellen werden gelöscht\(CloudSync.isEnabled ? ", auch in iCloud und auf deinen anderen Geräten" : ""). Das lässt sich nicht rückgängig machen.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                } footer: {
                    Text("Farben, Schrift und Hintergrundbild bleiben erhalten. Wenn du die Sammlung behalten möchtest, exportiere sie vorher als ZIP-Datei.")
                }

                Section {
                    TextField(Self.word, text: $input)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($isFocused)
                        .accessibilityLabel("Sicherheitswort")
                } header: {
                    Text("Gib zur Bestätigung das Wort \(Text(Self.word).bold()) ein")
                        .textCase(nil)
                }

                Section {
                    Button("Alle Daten löschen", role: .destructive, action: deleteAll)
                        .frame(maxWidth: .infinity)
                        .disabled(!Self.confirms(input))
                }
            }
            .navigationTitle("Alle Daten löschen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .alert("Löschen fehlgeschlagen", isPresented: $error.isPresent, presenting: error) { _ in
                Button("OK") {}
            } message: { Text($0) }
            .onAppear { isFocused = true }
        }
    }

    private func deleteAll() {
        guard Self.confirms(input) else { return }
        do {
            let count = items.count
            try context.deleteCollection()
            // Der letzte Export liegt noch als Zwischendatei in der App.
            try? FileManager.default.removeItem(at: ExportFile.temporaryArchive)
            onFinish("Gelöschte Hörbücher: \(count). Die Quellen vom ersten Start sind wieder angelegt.")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
