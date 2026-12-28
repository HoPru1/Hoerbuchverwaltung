import Foundation

/// Die Darstellung als Zeilen der CSV-Datei. `nil` heißt: nicht angegeben oder unbekannt.
///
/// Jede Einstellung ist eine eigene Zeile am Ende der Tabelle: `#Einstellung, Farben, Wald`.
/// So bleibt die Datei eine einzige Tabelle, die Numbers ohne Umwege öffnet.
struct AppearanceSettings: Equatable {
    var theme: AppTheme?
    var font: AppFont?
    var textSize: AppTextSize?

    var isEmpty: Bool { theme == nil && font == nil && textSize == nil }

    /// Name und Wert zum Anzeigen und Speichern.
    var pairs: [(name: String, value: String)] {
        [("Farben", theme?.title), ("Schriftart", font?.title), ("Schriftgröße", textSize?.title)]
            .compactMap { name, value in value.map { (name, $0) } }
    }

    // MARK: CSV

    private static let marker = "#Einstellung"

    static func isSettingRow(_ row: [String]) -> Bool {
        row.first { !$0.trimmed.isEmpty }?.trimmed.caseInsensitiveCompare(marker) == .orderedSame
    }

    func rows(width: Int) -> [[String]] {
        pairs.map { [Self.marker, $0.name, $0.value] + Array(repeating: "", count: max(0, width - 3)) }
    }

    init(rows: [[String]]) {
        func match<Option: CaseIterable>(_ text: String, _ title: (Option) -> String) -> Option? {
            Option.allCases.first { title($0).caseInsensitiveCompare(text) == .orderedSame }
        }
        for row in rows where Self.isSettingRow(row) {
            let cells = row.map(\.trimmed).filter { !$0.isEmpty }
            guard cells.count >= 3 else { continue }
            switch cells[1].lowercased() {
            case "farben": theme = match(cells[2], \.title)
            case "schriftart": font = match(cells[2], \.title)
            case "schriftgröße": textSize = match(cells[2], \.title)
            default: break
            }
        }
    }

    // MARK: UserDefaults

    init(defaults: UserDefaults = .standard) {
        func value<Option: RawRepresentable<String>>(_ key: String, _ fallback: Option) -> Option {
            defaults.string(forKey: key).flatMap(Option.init(rawValue:)) ?? fallback
        }
        theme = value(AppearanceKey.theme, .standard)
        font = value(AppearanceKey.font, .standard)
        textSize = value(AppearanceKey.textSize, .system)
    }

    func apply(to defaults: UserDefaults = .standard) {
        if let theme { defaults.set(theme.rawValue, forKey: AppearanceKey.theme) }
        if let font { defaults.set(font.rawValue, forKey: AppearanceKey.font) }
        if let textSize { defaults.set(textSize.rawValue, forKey: AppearanceKey.textSize) }
    }
}
