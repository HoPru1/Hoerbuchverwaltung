import UIKit

/// Hintergrundbild der Startseite. Liegt als Datei neben der Datenbank und gehört nur zu diesem Gerät.
@MainActor @Observable
final class StartBackground {
    static let shared = StartBackground(directory: .applicationSupportDirectory)

    private(set) var image: UIImage?
    @ObservationIgnored private let file: URL

    init(directory: URL) {
        file = directory.appending(path: "Startbild.jpg")
        image = (try? Data(contentsOf: file)).flatMap(UIImage.init(data:))
    }

    /// Die gespeicherte Datei für den Export.
    var data: Data? { image == nil ? nil : try? Data(contentsOf: file) }

    func set(_ data: Data) throws {
        guard let newImage = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        image = newImage
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        image = nil
    }
}
