import SwiftData
import SwiftUI

struct ImportView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var books: [Book]

    @State var file: CSVImport
    let onFinish: (String) -> Void

    @State private var mode: ImportMode = .merge
    @State private var appliesSettings = true
    @State private var isImporting = false
    @State private var errorText: String?

    var body: some View {
        let result = file.result()
        NavigationStack {
            ThemedForm {
                Section {
                    ForEach(ImportField.allCases.filter { $0 != .photo || file.archive != nil }) { columnPicker(for: $0) }
                    Toggle("Erste Zeile ist Überschrift", isOn: $file.hasHeader)
                } header: {
                    Text("Spalten zuordnen")
                } footer: {
                    Text(file.fileName)
                }

                if !books.isEmpty {
                    Section {
                        Picker("Vorhandene Hörbücher", selection: $mode) {
                            ForEach(ImportMode.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("Vorhandene Hörbücher")
                    } footer: {
                        Text(mode.explanation)
                    }
                }

                if hasSettings {
                    Section("Einstellungen") {
                        Toggle("Einstellungen übernehmen", isOn: $appliesSettings)
                        if appliesSettings {
                            ForEach(file.settings.pairs, id: \.name) { LabeledContent($0.name, value: $0.value) }
                            if file.archive?.hasBackground == true {
                                LabeledContent("Hintergrundbild", value: "Enthalten")
                            }
                        }
                    }
                }

                Section("Vorschau") {
                    LabeledContent("Hörbücher", value: result.entries.count, format: .number)
                    if file.archive != nil {
                        LabeledContent("Bilder", value: result.photoNames.count, format: .number)
                    }
                    if !file.notes.isEmpty { LabeledContent("Notizen", value: file.notes.count, format: .number) }
                    if file.skippedNotes > 0 { warning("\(file.skippedNotes) Notizen ohne Hörbuch oder Inhalt werden übersprungen") }
                    if result.missingPhotos > 0 { warning("\(result.missingPhotos) Bilder fehlen in der ZIP-Datei") }
                    if result.unreadableDates > 0 { warning("\(result.unreadableDates) Angaben bei „Gelesen am“ nicht lesbar, werden ausgelassen") }
                    if result.unreadableStatuses > 0 { warning("\(result.unreadableStatuses) Angaben bei „Status“ nicht lesbar, werden ausgelassen") }
                    if result.skippedRows > 0 { warning("\(result.skippedRows) Zeilen ohne Titel werden übersprungen") }
                    ForEach(Array(result.entries.prefix(5).enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading) {
                            Text(entry.title)
                            let details = [entry.values[.author], entry.values[.series]].compactMap { $0 } + entry.sources + entry.tags
                            if !details.isEmpty {
                                Text(details.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }.disabled(isImporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isImporting {
                        ProgressView()
                    } else {
                        Button("Importieren") { run(result) }.disabled(result.entries.isEmpty && !importsSettings)
                    }
                }
            }
            .interactiveDismissDisabled(isImporting)
            .alert("Import fehlgeschlagen", isPresented: $errorText.isPresent) {
                Button("OK") {}
            } message: { Text(errorText ?? "") }
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
    }

    private func columnPicker(for field: ImportField) -> some View {
        Picker(field.title, selection: Binding { file.columns[field] } set: { file.columns[field] = $0 }) {
            Text("Keine Spalte").tag(Int?.none)
            ForEach(Array(file.columnTitles.enumerated()), id: \.offset) { index, title in
                Text(title).tag(Int?.some(index))
            }
        }
    }

    private var hasSettings: Bool { !file.settings.isEmpty || file.archive?.hasBackground == true }
    private var importsSettings: Bool { appliesSettings && hasSettings }

    private func run(_ result: CSVImport.Result) {
        isImporting = true
        Task {
            let file = file, names = result.photoNames
            let photos = await Task.detached(priority: .userInitiated) { file.loadPhotos(names) }.value
            finish(result, photos: photos)
            isImporting = false
        }
    }

    private func finish(_ result: CSVImport.Result, photos: [String: PhotoProcessing.Result]) {
        do {
            let summary = try context.importEntries(result.entries, notes: file.notes, mode: mode, photos: photos)
            if importsSettings {
                file.settings.apply()
                if let background = file.archive?.background { try StartBackground.shared.set(background) }
            }
            let unreadable = Set(result.photoNames).count - photos.count
            dismiss()
            onFinish("\(summary.added) neu, \(summary.updated) aktualisiert, \(summary.unchanged) unverändert."
                + (file.notes.isEmpty ? "" : " \(summary.addedNotes) neue Notizen.")
                + (summary.orphanedNotes > 0 ? " \(summary.orphanedNotes) Notizen ohne passendes Hörbuch ausgelassen." : "")
                + (photos.isEmpty ? "" : " \(photos.count) Bilder eingelesen.")
                + (unreadable > 0 ? " \(unreadable) Bilder waren nicht lesbar." : "")
                + (importsSettings ? " Einstellungen übernommen." : ""))
        } catch {
            errorText = error.localizedDescription
        }
    }
}
