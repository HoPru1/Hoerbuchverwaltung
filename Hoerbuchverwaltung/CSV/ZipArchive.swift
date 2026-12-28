import Compression
import Foundation
import zlib

enum ZipError: LocalizedError {
    case damaged, unsupported, tooLarge

    var errorDescription: String? {
        switch self {
        case .damaged: "Die ZIP-Datei ist beschädigt oder unvollständig."
        case .unsupported: "Diese Art von ZIP-Datei wird nicht unterstützt."
        case .tooLarge: "Der Export ist zu groß für eine ZIP-Datei."
        }
    }
}

/// Schreibt eine ZIP-Datei Stück für Stück. Unkomprimiert, denn JPEG lässt sich nicht weiter verkleinern.
struct ZipWriter {
    private let handle: FileHandle
    private var offset = 0
    private var count = 0
    private var directory = Data()
    private let time: UInt16
    private let date: UInt16

    init(url: URL) throws {
        try Data().write(to: url)
        handle = try FileHandle(forWritingTo: url)
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: .now)
        time = UInt16(now.hour! << 11 | now.minute! << 5 | now.second! / 2)
        date = UInt16(max(0, now.year! - 1980) << 9 | now.month! << 5 | now.day!)
    }

    mutating func add(_ name: String, _ data: Data) throws {
        let nameData = Data(name.utf8)
        guard offset + data.count < Int(UInt32.max) - 1_000_000, count < Int(UInt16.max) - 1 else { throw ZipError.tooLarge }

        var common = Data()
        common.append16(20) // benötigte Version
        common.append16(0x0800) // Namen in UTF-8
        common.append16(0) // unkomprimiert
        common.append16(time)
        common.append16(date)
        common.append32(data.crc32)
        common.append32(UInt32(data.count))
        common.append32(UInt32(data.count))
        common.append16(UInt16(nameData.count))
        common.append16(0)

        var header = Data()
        header.append32(0x0403_4B50)
        header.append(common)
        header.append(nameData)
        try handle.write(contentsOf: header)
        try handle.write(contentsOf: data)

        directory.append32(0x0201_4B50)
        directory.append16(20)
        directory.append(common)
        directory.append16(0) // Kommentar
        directory.append16(0) // Datenträger
        directory.append16(0)
        directory.append32(0)
        directory.append32(UInt32(offset))
        directory.append(nameData)

        offset += header.count + data.count
        count += 1
    }

    func finish() throws {
        var end = Data()
        end.append32(0x0605_4B50)
        end.append16(0)
        end.append16(0)
        end.append16(UInt16(count))
        end.append16(UInt16(count))
        end.append32(UInt32(directory.count))
        end.append32(UInt32(offset))
        end.append16(0)
        try handle.write(contentsOf: directory + end)
        try handle.close()
    }
}

/// Liest ZIP-Dateien, auch solche, die der Finder oder die Dateien-App neu gepackt hat.
struct ZipArchive {
    private struct Entry {
        let method: UInt16
        let crc: UInt32
        let compressedSize, size, offset: Int
    }

    private static let maxEntrySize = 200_000_000

    private let data: Data
    private let entries: [String: Entry]
    var names: [String] { Array(entries.keys) }

    static func isZip(_ data: Data) -> Bool { data.prefix(4) == Data([0x50, 0x4B, 3, 4]) }

    init(data: Data) throws {
        self.data = data
        // Das Verzeichnis steht am Ende, dahinter höchstens noch ein Kommentar.
        var end = data.count - 22
        let lowest = max(0, end - 65_535)
        while end >= lowest, try data.read32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= lowest else { throw ZipError.damaged }

        var position = Int(try data.read32(end + 16))
        var entries: [String: Entry] = [:]
        for _ in 0..<(try data.read16(end + 10)) {
            guard try data.read32(position) == 0x0201_4B50 else { throw ZipError.damaged }
            let flags = try data.read16(position + 8)
            let compressed = try data.read32(position + 20), size = try data.read32(position + 24)
            let offset = try data.read32(position + 42)
            guard flags & 1 == 0, ![compressed, size, offset].contains(.max) else { throw ZipError.unsupported }
            let nameLength = Int(try data.read16(position + 28))
            let name = String(decoding: try data.slice(position + 46, nameLength), as: UTF8.self)
            entries[name] = Entry(method: try data.read16(position + 10), crc: try data.read32(position + 16),
                                  compressedSize: Int(compressed), size: Int(size), offset: Int(offset))
            position += 46 + nameLength + Int(try data.read16(position + 30)) + Int(try data.read16(position + 32))
        }
        self.entries = entries
    }

    func contents(of name: String) throws -> Data {
        guard let entry = entries[name] else { throw ZipError.damaged }
        guard entry.size <= Self.maxEntrySize else { throw ZipError.unsupported }
        guard try data.read32(entry.offset) == 0x0403_4B50 else { throw ZipError.damaged }
        let start = entry.offset + 30 + Int(try data.read16(entry.offset + 26)) + Int(try data.read16(entry.offset + 28))
        let packed = try data.slice(start, entry.compressedSize)

        let result: Data
        switch entry.method {
        case 0: result = packed
        case 8: result = try Self.inflate(packed, size: entry.size)
        default: throw ZipError.unsupported
        }
        guard result.count == entry.size, result.crc32 == entry.crc else { throw ZipError.damaged }
        return result
    }

    private static func inflate(_ packed: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        var result = Data(count: size)
        let written = result.withUnsafeMutableBytes { target in
            packed.withUnsafeBytes { source in
                compression_decode_buffer(
                    target.bindMemory(to: UInt8.self).baseAddress!, size,
                    source.bindMemory(to: UInt8.self).baseAddress!, packed.count,
                    nil, COMPRESSION_ZLIB
                )
            }
        }
        guard written == size else { throw ZipError.damaged }
        return result
    }
}

private extension Data {
    var crc32: UInt32 {
        withUnsafeBytes { UInt32(zlib.crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt(count))) }
    }

    mutating func append16(_ value: UInt16) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
    mutating func append32(_ value: UInt32) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }

    /// Kopie des Bereichs, mit geprüften Grenzen.
    func slice(_ offset: Int, _ length: Int) throws -> Data {
        guard offset >= 0, length >= 0, offset <= count - length else { throw ZipError.damaged }
        return subdata(in: startIndex + offset ..< startIndex + offset + length)
    }

    func read16(_ offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { throw ZipError.damaged }
        return UInt16(self[startIndex + offset]) | UInt16(self[startIndex + offset + 1]) << 8
    }

    func read32(_ offset: Int) throws -> UInt32 {
        UInt32(try read16(offset)) | UInt32(try read16(offset + 2)) << 16
    }
}
