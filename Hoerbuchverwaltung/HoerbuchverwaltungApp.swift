import SwiftData
import SwiftUI

@main
struct HoerbuchverwaltungApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = CloudSync.isEnabled ? try Self.syncedContainer() : try .sammlung()
            // Mit Sync erst nach dem ersten Abgleich, sonst kämen anderswo gelöschte Werte zurück.
            if !CloudSync.isEnabled { try container.mainContext.addDefaultLabelsOnFirstLaunch() }
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
    }

    /// Lässt sich der Sync nicht einrichten, öffnet die App dieselbe Datenbank ohne ihn.
    private static func syncedContainer() throws -> ModelContainer {
        let monitor = CloudSyncMonitor.shared
        monitor.start()
        let container: ModelContainer
        do {
            container = try .sammlung(synced: true)
        } catch {
            container = try .sammlung()
            monitor.fail(error)
        }
        monitor.attach(container.mainContext)
        return container
    }

    var body: some Scene {
        WindowGroup {
            RootView().modifier(AppearanceModifier())
        }
        .modelContainer(container)
    }
}

extension ModelContainer {
    /// Mit und ohne Sync ist es dieselbe Datei, vorhandene Hörbücher bleiben beim Umschalten also erhalten.
    /// Deshalb darf die Konfiguration keinen eigenen Namen bekommen.
    static func sammlung(inMemory: Bool = false, synced: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: synced ? .private(CloudSync.containerIdentifier) : .none
        )
        return try ModelContainer(for: Book.self, Tag.self, BookSource.self, BookNote.self, configurations: configuration)
    }
}
