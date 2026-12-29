import CloudKit
import CoreData
import SwiftData

/// Schalter und Container des iCloud-Syncs. Eingeschaltet wird er in `Config/iCloud.xcconfig`.
enum CloudSync {
    #if ICLOUD_SYNC
    /// Tests laufen ohne Sync, denn ohne Signierung fehlt die iCloud-Berechtigung.
    static let isEnabled = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    #else
    static let isEnabled = false
    #endif

    /// Muss zu `Config/iCloud.entitlements` passen.
    static var containerIdentifier: String { "iCloud." + (Bundle.main.bundleIdentifier ?? "") }
}

enum CloudSyncState: Equatable {
    case waiting
    case synced(Date)
    case noAccount
    case failed(String)

    var text: String {
        switch self {
        case .waiting: "Wird verbunden …"
        case .synced(let date): "Zuletzt \(date.formatted(date: .abbreviated, time: .shortened))"
        case .noAccount: "Nicht bei iCloud angemeldet"
        case .failed: "Nicht möglich"
        }
    }

    var hint: String {
        switch self {
        case .waiting, .synced:
            "Hörbücher, Notizen, Bilder, Tags und Quellen werden über deinen iCloud-Account abgeglichen. Darstellung und Hintergrundbild gelten nur für dieses Gerät."
        case .noAccount:
            "Melde dich in den iOS-Einstellungen bei iCloud an und erlaube dort iCloud für diese App. Bis dahin bleibt die Sammlung nur auf diesem Gerät."
        case .failed(let reason):
            "Die Sammlung ist auf diesem Gerät gespeichert. iCloud meldet: \(reason)"
        }
    }
}

/// Verfolgt den Abgleich, den SwiftData im Hintergrund ausführt, und räumt danach die Tags und Quellen auf.
@MainActor @Observable
final class CloudSyncMonitor {
    static let shared = CloudSyncMonitor()

    private(set) var state = CloudSyncState.waiting
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    /// Vor dem Öffnen der Datenbank aufrufen, sonst gehen die ersten Meldungen verloren.
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { notification in
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event,
                  let end = event.endDate else { return }
            let isImport = event.type == .import, succeeded = event.succeeded
            let reason = event.error?.localizedDescription ?? "Unbekannter Fehler"
            MainActor.assumeIsolated {
                CloudSyncMonitor.shared.finished(isImport: isImport, succeeded: succeeded, reason: reason, at: end)
            }
        }
    }

    func attach(_ context: ModelContext) { self.context = context }

    func fail(_ error: any Error) { state = .failed(error.localizedDescription) }

    private func finished(isImport: Bool, succeeded: Bool, reason: String, at end: Date) {
        if succeeded {
            // Die Einrichtung allein überträgt noch nichts.
            if isImport { tidyLabels(merge: true) }
            if isImport || state != .waiting { state = .synced(end) }
        } else {
            Task {
                let account = try? await CKContainer(identifier: CloudSync.containerIdentifier).accountStatus()
                if account == .noAccount {
                    state = .noAccount
                    tidyLabels(merge: false)
                } else {
                    state = .failed(reason)
                }
            }
        }
    }

    private func tidyLabels(merge: Bool) {
        guard let context else { return }
        do {
            // Erst nach einem vollständigen Import, damit die Zuordnungen zu den Hörbüchern schon da sind.
            if merge { try context.mergeDuplicateLabels() }
            try context.addDefaultLabelsAfterFirstSync()
        } catch {
            fail(error)
        }
    }
}

extension ModelContext {
    /// Zwei Geräte können denselben Tag oder dieselbe Quelle unabhängig voneinander anlegen.
    /// Der älteste Eintrag bleibt und übernimmt die Hörbücher, so entscheiden alle Geräte gleich.
    func mergeDuplicateLabels() throws {
        do {
            try mergeDuplicates(of: Tag.self)
            try mergeDuplicates(of: BookSource.self)
            if hasChanges { try save() }
        } catch {
            rollback()
            throw error
        }
    }

    private func mergeDuplicates<Item: BookLabel>(of type: Item.Type) throws {
        let groups = Dictionary(grouping: try fetch(FetchDescriptor<Item>())) { $0.name.trimmed.lowercased() }
        for group in groups.values where group.count > 1 {
            let sorted = group.sorted { $0.createdAt < $1.createdAt }
            let kept = sorted[0]
            for duplicate in sorted.dropFirst() {
                let known = Set((kept.books ?? []).map(\.persistentModelID))
                kept.books = (kept.books ?? []) + (duplicate.books ?? []).filter { !known.contains($0.persistentModelID) }
                delete(duplicate)
            }
        }
    }

    /// Ein anderes Gerät kann einen Eintrag löschen, während er hier noch geöffnet ist.
    func stillContains<Model: PersistentModel>(_ model: Model) throws -> Bool {
        guard model.modelContext != nil else { return false }
        let id = model.persistentModelID
        return try fetchCount(FetchDescriptor<Model>(predicate: #Predicate { $0.persistentModelID == id })) > 0
    }
}
