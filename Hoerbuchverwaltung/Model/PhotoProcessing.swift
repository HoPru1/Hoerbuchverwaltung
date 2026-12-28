import UIKit

enum PhotoProcessing {
    struct Result: Sendable {
        let photo: Data
        let thumbnail: Data
    }

    /// Verkleinert Fotos aus Mediathek und Bildersuche, damit die Datenbank klein bleibt
    /// und später in iCloud passt.
    static func prepare(_ data: Data, maxSide: CGFloat = 1600) -> Result? {
        guard let image = UIImage(data: data),
              let photo = resized(image, maxSide: maxSide)?.jpegData(compressionQuality: 0.8),
              let thumbnail = resized(image, maxSide: 400)?.jpegData(compressionQuality: 0.7)
        else { return nil }
        return Result(photo: photo, thumbnail: thumbnail)
    }

    /// Für Bilder aus einem Export: Passende JPEGs bleiben unverändert, damit wiederholtes
    /// Sichern und Einlesen nichts verschlechtert.
    static func restore(_ data: Data) -> Result? {
        guard data.starts(with: [0xFF, 0xD8]), let image = UIImage(data: data),
              max(image.size.width, image.size.height) * image.scale <= 1600
        else { return prepare(data) }
        return resized(image, maxSide: 400)?.jpegData(compressionQuality: 0.7).map { Result(photo: data, thumbnail: $0) }
    }

    private static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { context in
            // Durchsichtige Bilder aus dem Netz bekämen sonst einen schwarzen Grund.
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: target))
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
