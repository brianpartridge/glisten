//
//  RemoteZip.swift
//  Glisten
//

import Compression
import Foundation

/// Reads a zip file on a server one part at a time, with HTTP range requests. The app reads
/// the list of files at the end of the zip, then downloads and extracts only the files that it
/// needs. iOS has no zip API, so the parsing is here and the Compression framework inflates.
enum RemoteZip {
    struct Entry: Equatable, Sendable {
        /// The path in the zip, for example "Model/Unet.mlmodelc/model.mil".
        var name: String
        /// 0 for stored, 8 for deflate.
        var method: UInt16
        var compressedSize: Int64
        var uncompressedSize: Int64
        var localHeaderOffset: Int64

        var isFolder: Bool { name.hasSuffix("/") }
    }

    enum ZipError: Error, Equatable {
        case noDirectory
        case badDirectory
        case badLocalHeader
        case unsupportedMethod(UInt16)
        case inflateFailed
    }

    /// The bytes at the end of the zip that the app reads to find the directory.
    static let tailLength: Int64 = 65_536

    // MARK: - Directory

    /// The offset and the size of the central directory, from the last bytes of the zip.
    /// `tail` is the last `tail.count` bytes of a file of `fileSize` bytes.
    static func directoryLocation(tail: Data, fileSize: Int64) throws -> (offset: Int64, size: Int64) {
        let bytes = [UInt8](tail)
        // The zip64 end record, if there is one. It is necessary when a value is too large
        // for 32 bits.
        if let index = lastIndex(of: [0x50, 0x4B, 0x06, 0x06], in: bytes), index + 56 <= bytes.count {
            return (Int64(readUInt64(bytes, index + 48)), Int64(readUInt64(bytes, index + 40)))
        }
        guard let index = lastIndex(of: [0x50, 0x4B, 0x05, 0x06], in: bytes), index + 20 <= bytes.count else {
            throw ZipError.noDirectory
        }
        return (Int64(readUInt32(bytes, index + 16)), Int64(readUInt32(bytes, index + 12)))
    }

    /// The entries of a central directory.
    static func entries(inDirectory data: Data) throws -> [Entry] {
        let bytes = [UInt8](data)
        var entries: [Entry] = []
        var position = 0
        while position + 46 <= bytes.count, readUInt32(bytes, position) == 0x0201_4B50 {
            let nameLength = Int(readUInt16(bytes, position + 28))
            let extraLength = Int(readUInt16(bytes, position + 30))
            let commentLength = Int(readUInt16(bytes, position + 32))
            let nameStart = position + 46
            guard nameStart + nameLength + extraLength <= bytes.count else { throw ZipError.badDirectory }
            var compressed = Int64(readUInt32(bytes, position + 20))
            var uncompressed = Int64(readUInt32(bytes, position + 24))
            var offset = Int64(readUInt32(bytes, position + 42))
            guard let name = String(bytes: bytes[nameStart..<nameStart + nameLength], encoding: .utf8) else {
                throw ZipError.badDirectory
            }
            // A value of 0xFFFFFFFF means that the zip64 extra field has the real value.
            let extra = Array(bytes[nameStart + nameLength..<nameStart + nameLength + extraLength])
            var values = zip64Values(in: extra)
            if uncompressed == 0xFFFF_FFFF, !values.isEmpty { uncompressed = Int64(values.removeFirst()) }
            if compressed == 0xFFFF_FFFF, !values.isEmpty { compressed = Int64(values.removeFirst()) }
            if offset == 0xFFFF_FFFF, !values.isEmpty { offset = Int64(values.removeFirst()) }
            entries.append(Entry(
                name: name,
                method: readUInt16(bytes, position + 10),
                compressedSize: compressed,
                uncompressedSize: uncompressed,
                localHeaderOffset: offset
            ))
            position = nameStart + nameLength + extraLength + commentLength
        }
        guard !entries.isEmpty else { throw ZipError.badDirectory }
        return entries
    }

    /// The offset of the first data byte of an entry, from the first 30 bytes of its local
    /// header. The local header can have a different extra field than the directory.
    static func dataOffset(of entry: Entry, localHeader: Data) throws -> Int64 {
        let bytes = [UInt8](localHeader)
        guard bytes.count >= 30, readUInt32(bytes, 0) == 0x0403_4B50 else { throw ZipError.badLocalHeader }
        let nameLength = Int64(readUInt16(bytes, 26))
        let extraLength = Int64(readUInt16(bytes, 28))
        return entry.localHeaderOffset + 30 + nameLength + extraLength
    }

    // MARK: - Inflate

    /// Inflates raw deflate data (zip method 8). `read` gives the next part of the input, or
    /// nil at the end. `write` gets each part of the output.
    static func inflate(read: () throws -> Data?, write: (Data) throws -> Void) throws {
        try withoutActuallyEscaping(write) { write in
            let filter = try OutputFilter(.decompress, using: .zlib) { data in
                if let data { try write(data) }
            }
            while let chunk = try read() {
                try filter.write(chunk)
            }
            try filter.finalize()
        }
    }

    // MARK: - Helpers

    private static func zip64Values(in extra: [UInt8]) -> [UInt64] {
        var position = 0
        while position + 4 <= extra.count {
            let id = readUInt16(extra, position)
            let size = Int(readUInt16(extra, position + 2))
            if id == 0x0001 {
                var values: [UInt64] = []
                var index = position + 4
                while index + 8 <= min(extra.count, position + 4 + size) {
                    values.append(readUInt64(extra, index))
                    index += 8
                }
                return values
            }
            position += 4 + size
        }
        return []
    }

    private static func lastIndex(of signature: [UInt8], in bytes: [UInt8]) -> Int? {
        guard bytes.count >= signature.count else { return nil }
        for index in stride(from: bytes.count - signature.count, through: 0, by: -1)
            where bytes[index..<index + signature.count].elementsEqual(signature) {
            return index
        }
        return nil
    }

    static func readUInt16(_ bytes: [UInt8], _ index: Int) -> UInt16 {
        UInt16(bytes[index]) | UInt16(bytes[index + 1]) << 8
    }

    static func readUInt32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[index + $1]) << (8 * $1) }
    }

    static func readUInt64(_ bytes: [UInt8], _ index: Int) -> UInt64 {
        (0..<8).reduce(0) { $0 | UInt64(bytes[index + $1]) << (8 * $1) }
    }
}
