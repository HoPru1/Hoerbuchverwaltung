import Foundation

enum CSVCoder {
    /// Numbers schreibt UTF-8, ältere Dateien können aber anders kodiert sein.
    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        var text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .macOSRoman)
        if text?.unicodeScalars.first == "\u{FEFF}" {
            text?.unicodeScalars.removeFirst()
        }
        return text
    }

    /// Zerlegt CSV-Text in Zeilen. Leere Zeilen werden weggelassen.
    static func parse(_ text: String) -> [[String]] {
        let separator = detectSeparator(in: text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false

        func endRow() {
            row.append(field)
            field = ""
            if row.contains(where: { !$0.trimmed.isEmpty }) { rows.append(row) }
            row = []
        }

        // Swift fasst "\r\n" zu einem einzigen Character zusammen.
        var iterator = text.makeIterator()
        var pending = iterator.next()
        while let character = pending {
            pending = iterator.next()
            if inQuotes {
                if character != "\"" {
                    field.append(character)
                } else if pending == "\"" {
                    field.append("\"")
                    pending = iterator.next()
                } else {
                    inQuotes = false
                }
            } else if character == "\"" && field.isEmpty {
                inQuotes = true
            } else if character == separator {
                row.append(field)
                field = ""
            } else if character.isNewline {
                endRow()
            } else {
                field.append(character)
            }
        }
        endRow()
        return rows
    }

    /// Nimmt das Trennzeichen, das außerhalb von Anführungszeichen am häufigsten vorkommt.
    static func detectSeparator(in text: String) -> Character {
        var counts: [Character: Int] = [";": 0, ",": 0, "\t": 0]
        var inQuotes = false
        var lines = 0
        for character in text {
            if character == "\"" { inQuotes.toggle() }
            guard !inQuotes else { continue }
            if character.isNewline {
                lines += 1
                if lines == 20 { break }
            } else if counts[character] != nil {
                counts[character]! += 1
            }
        }
        let best = counts.values.max() ?? 0
        return [";", "\t", ","].first { counts[$0] == best } ?? ";"
    }

    /// UTF-8 mit BOM und Semikolon, damit Numbers und Excel Umlaute und Spalten erkennen.
    static func encode(_ rows: [[String]]) -> Data {
        let text = rows
            .map { $0.map(escape).joined(separator: ";") }
            .joined(separator: "\r\n")
        return Data(("\u{FEFF}" + text + "\r\n").utf8)
    }

    private static func escape(_ field: String) -> String {
        let needsQuotes = field.contains { $0 == ";" || $0 == "," || $0 == "\t" || $0 == "\"" || $0.isNewline }
        return needsQuotes ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
    }
}
