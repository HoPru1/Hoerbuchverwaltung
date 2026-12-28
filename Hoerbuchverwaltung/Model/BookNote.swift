import Foundation
import SwiftData

/// Eine Notiz zu einem Hörbuch, zum Beispiel eine Rezension oder eine Zusammenfassung.
/// Für CloudKit gelten dieselben Regeln wie bei `Book`.
@Model
final class BookNote {
    var title: String = ""
    var text: String = ""
    /// Vollständige Webadresse oder leer.
    var link: String = ""
    var createdAt: Date = Date.now
    var book: Book?

    init(title: String = "", text: String = "", link: String = "", createdAt: Date = .now) {
        self.title = title
        self.text = text
        self.link = link
        self.createdAt = createdAt
    }

    var url: URL? { WebLink.url(from: link) }
}

extension Book {
    /// Neueste zuerst.
    var sortedNotes: [BookNote] { (notes ?? []).sorted { $0.createdAt > $1.createdAt } }
}

enum WebLink {
    /// Nur Webadressen. Ein fehlendes „https://“ wird ergänzt.
    static func url(from input: String) -> URL? {
        let text = input.trimmed
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        guard let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        return url
    }

    /// Kurzer Name zum Anzeigen, z. B. "wikipedia.org".
    static func displayName(_ url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Der Text mit antippbaren Webadressen.
    static func linked(_ text: String) -> AttributedString {
        let result = NSMutableAttributedString(string: text)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        for match in detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
            result.addAttribute(.link, value: url, range: match.range)
        }
        return AttributedString(result)
    }
}
