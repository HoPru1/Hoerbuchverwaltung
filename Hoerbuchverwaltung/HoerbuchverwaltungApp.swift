import SwiftData
import SwiftUI

@main
struct HoerbuchverwaltungApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer.sammlung()
            try container.mainContext.addDefaultLabelsOnFirstLaunch()
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView().modifier(AppearanceModifier())
        }
        .modelContainer(container)
    }
}

extension ModelContainer {
    /// iCloud-Sync ist aus, weil er eine bezahlte Developer-Program-Mitgliedschaft braucht.
    static func sammlung(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        return try ModelContainer(for: Book.self, Tag.self, BookSource.self, BookNote.self, configurations: configuration)
    }
}
