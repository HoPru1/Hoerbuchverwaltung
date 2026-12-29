import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var books: [Book]

    @State private var csvImport: CSVImport?
    @State private var showsImporter = false
    @State private var showsExporter = false
    @State private var export: ExportFile?
    @State private var isPreparing = false
    @State private var showsDeleteAll = false
    @State private var message: Message?

    var body: some View {
        ThemedForm {
            Section {
                Button("Importieren (ZIP oder CSV)", systemImage: "square.and.arrow.down") { showsImporter = true }
                Button(action: exportArchive) {
                    Label {
                        Text(isPreparing ? "Export wird vorbereitet …" : "Mit Bildern exportieren (ZIP)")
                    } icon: {
                        if isPreparing { ProgressView() } else { Image(systemName: "photo.on.rectangle") }
                    }
                }
                Button("Nur Tabelle exportieren (CSV)", systemImage: "tablecells") {
                    do {
                        export = ExportFile(csv: try CSVExport(books: books))
                        showsExporter = true
                    } catch {
                        message = Message(title: "Export fehlgeschlagen", text: error.localizedDescription)
                    }
                }
            } header: {
                Text("Daten")
            } footer: {
                Text("Die ZIP-Datei enthält die Tabelle, die Notizen, alle Bilder der Hörbücher und das Hintergrundbild. Die CSV-Datei enthält nur die Tabelle der Hörbücher, zum Beispiel für Numbers. Farben, Schriftart und Schriftgröße sind in beiden dabei.")
            }

            Section {
                NavigationLink { LabelsView<BookSource>() } label: { Label("Quellen", systemImage: BookSource.wording.symbol) }
                NavigationLink { LabelsView<Tag>() } label: { Label("Tags", systemImage: Tag.wording.symbol) }
                NavigationLink { AppearanceView() } label: { Label("Darstellung", systemImage: "paintpalette") }
            }

            if CloudSync.isEnabled {
                let state = CloudSyncMonitor.shared.state
                Section {
                    LabeledContent { Text(state.text) } label: { Label("iCloud-Sync", systemImage: "icloud") }
                } footer: {
                    Text(state.hint)
                }
            }

            Section("Sammlung") {
                LabeledContent("Hörbücher", value: books.count, format: .number)
                LabeledContent("Davon gehört", value: books.count { $0.status == .heard }, format: .number)
            }

            Section { LabeledContent("Version", value: Self.version) }

            Section {
                Button("Alle Daten löschen", systemImage: "trash", role: .destructive) { showsDeleteAll = true }
                    .foregroundStyle(.red)
                    .disabled(isPreparing)
            } footer: {
                Text("Löscht alle Hörbücher, Notizen, Bilder und eigenen Tags und Quellen. Vorher kommt eine Sicherheitsabfrage.")
            }
        }
        .navigationTitle("Einstellungen")
        .sheet(item: $csvImport) { file in
            ImportView(file: file) { message = Message(title: "Import abgeschlossen", text: $0) }
        }
        .sheet(isPresented: $showsDeleteAll) {
            DeleteAllView { message = Message(title: "Alle Daten gelöscht", text: $0) }
        }
        .fileImporter(
            isPresented: $showsImporter,
            allowedContentTypes: [.zip, .commaSeparatedText, .tabSeparatedText, .plainText],
            onCompletion: openFile
        )
        .fileExporter(
            isPresented: $showsExporter,
            document: export,
            contentType: export?.contentType ?? .commaSeparatedText,
            defaultFilename: ExportFile.defaultFileName
        ) { result in
            switch result {
            case .success(let url):
                message = Message(title: "Export gesichert", text: "Die Sammlung (Hörbücher: \(books.count)) und die Einstellungen wurden in „\(url.lastPathComponent)“ gesichert.")
            case .failure(let error):
                message = Message(title: "Export fehlgeschlagen", text: error.localizedDescription)
            }
        }
        .alert(message?.title ?? "", isPresented: $message.isPresent, presenting: message) { _ in
            Button("OK") {}
        } message: { Text($0.text) }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    private func exportArchive() {
        guard !isPreparing else { return }
        isPreparing = true
        let container = context.container
        let settings = AppearanceSettings(), background = StartBackground.shared.data
        Task {
            defer { isPreparing = false }
            do {
                // Nicht gesicherte Änderungen sähe der eigene Kontext des Exports nicht.
                try context.save()
                export = ExportFile(zip: try await Task.detached(priority: .userInitiated) {
                    let url = ExportFile.temporaryArchive
                    let books = try ModelContext(container).fetch(FetchDescriptor<Book>())
                    try CollectionArchive.write(books: books, settings: settings, background: background, to: url)
                    return url
                }.value)
                showsExporter = true
            } catch {
                message = Message(title: "Export fehlgeschlagen", text: error.localizedDescription)
            }
        }
    }

    private func openFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            csvImport = try CSVImport(data: Data(contentsOf: url), fileName: url.lastPathComponent)
        } catch {
            message = Message(title: "Import fehlgeschlagen", text: error.localizedDescription)
        }
    }
}
