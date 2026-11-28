//
//  RemoteZipTests.swift
//  GlistenTests
//

import Compression
import Foundation
import Testing
@testable import GlistenCore

/// Builds small zips in memory, so the tests need no network and no files.
struct RemoteZipTests {
    private struct TestFile {
        var name: String
        var content: Data
        var deflated: Bool
    }

    private func deflate(_ data: Data) throws -> Data {
        var output = Data()
        let filter = try OutputFilter(.compress, using: .zlib) { data in if let data { output.append(data) } }
        try filter.write(data)
        try filter.finalize()
        return output
    }

    private func le16(_ value: Int) -> Data { withUnsafeBytes(of: UInt16(value).littleEndian) { Data($0) } }
    private func le32(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }

    /// A zip with the files, and the entries that the parser must find.
    private func makeZip(_ files: [TestFile]) throws -> (zip: Data, entries: [RemoteZip.Entry]) {
        var zip = Data()
        var directory = Data()
        var entries: [RemoteZip.Entry] = []
        for file in files {
            let stored = file.deflated ? try deflate(file.content) : file.content
            let method = file.deflated ? 8 : 0
            let name = Data(file.name.utf8)
            let offset = zip.count
            // A local extra field of 4 bytes that the directory does not have.
            let local: [Data] = [
                le32(0x0403_4B50), le16(20), le16(0), le16(method), le32(0), le32(0),
                le32(stored.count), le32(file.content.count), le16(name.count), le16(4),
                name, Data([0xAA, 0xBB, 0x00, 0x00]), stored
            ]
            local.forEach { zip.append($0) }
            let central: [Data] = [
                le32(0x0201_4B50), le16(20), le16(20), le16(0), le16(method), le32(0), le32(0),
                le32(stored.count), le32(file.content.count), le16(name.count), le16(0), le16(0),
                le16(0), le16(0), le32(0), le32(offset), name
            ]
            central.forEach { directory.append($0) }
            entries.append(RemoteZip.Entry(
                name: file.name, method: UInt16(method), compressedSize: Int64(stored.count),
                uncompressedSize: Int64(file.content.count), localHeaderOffset: Int64(offset)
            ))
        }
        let directoryOffset = zip.count
        zip += directory
        let end: [Data] = [
            le32(0x0605_4B50), le16(0), le16(0), le16(files.count), le16(files.count),
            le32(directory.count), le32(directoryOffset), le16(0)
        ]
        end.forEach { zip.append($0) }
        return (zip, entries)
    }

    private let files = [
        TestFile(name: "Model/", content: Data(), deflated: false),
        TestFile(name: "Model/vocab.json", content: Data(repeating: 65, count: 5_000), deflated: true),
        TestFile(name: "Model/Unet.mlmodelc/model.mil", content: Data("program".utf8), deflated: false)
    ]

    @Test func directoryGivesEachEntry() throws {
        let (zip, expected) = try makeZip(files)
        let tail = zip.suffix(Int(RemoteZip.tailLength))

        let location = try RemoteZip.directoryLocation(tail: Data(tail), fileSize: Int64(zip.count))
        let directory = zip.subdata(in: Int(location.offset)..<Int(location.offset + location.size))
        let entries = try RemoteZip.entries(inDirectory: directory)

        #expect(entries == expected)
        #expect(entries.map(\.isFolder) == [true, false, false])
    }

    @Test func localHeaderGivesTheDataOfEachEntry() throws {
        let (archive, entries) = try makeZip(files)

        for (file, entry) in zip(files, entries) where !entry.isFolder {
            let header = archive.subdata(in: Int(entry.localHeaderOffset)..<Int(entry.localHeaderOffset) + 30)
            let start = Int(try RemoteZip.dataOffset(of: entry, localHeader: header))
            let stored = archive.subdata(in: start..<start + Int(entry.compressedSize))
            let content = entry.method == 8 ? try inflate(stored) : stored
            #expect(content == file.content)
        }
    }

    @Test func inflateWorksInSmallParts() throws {
        let content = Data((0..<200_000).map { UInt8($0 % 251) })
        let deflated = try deflate(content)

        #expect(try inflate(deflated, chunkSize: 1_000) == content)
    }

    @Test func dataWithNoDirectoryThrows() {
        #expect(throws: RemoteZip.ZipError.noDirectory) {
            try RemoteZip.directoryLocation(tail: Data(repeating: 0, count: 100), fileSize: 100)
        }
    }

    @Test func badLocalHeaderThrows() {
        let entry = RemoteZip.Entry(name: "a", method: 0, compressedSize: 1, uncompressedSize: 1, localHeaderOffset: 0)
        #expect(throws: RemoteZip.ZipError.badLocalHeader) {
            try RemoteZip.dataOffset(of: entry, localHeader: Data(repeating: 0, count: 30))
        }
    }

    private func inflate(_ data: Data, chunkSize: Int = 4_096) throws -> Data {
        var position = 0
        var output = Data()
        try RemoteZip.inflate(
            read: {
                guard position < data.count else { return nil }
                let end = min(position + chunkSize, data.count)
                defer { position = end }
                return data.subdata(in: position..<end)
            },
            write: { output.append($0) }
        )
        return output
    }
}

@MainActor
struct StableDiffusionModelTests {
    @Test func eachModelHasItsOwnFolder() {
        let folders = Set(StableDiffusionModel.all.map(\.folder))

        #expect(folders.count == StableDiffusionModel.Key.allCases.count)
        #expect(StableDiffusionModel.model(.stableDiffusion15).folder.lastPathComponent == "StableDiffusion15")
    }

    @Test func communityModelsSkipTheControlNetUNetAndAddTheSafetyChecker() throws {
        for id in [StableDiffusionModel.Key.toonYou, .dreamShaper] {
            let parts = StableDiffusionModel.model(id).parts
            guard case let .zip(_, _, skipping) = try #require(parts.first),
                  case let .files(_, files) = try #require(parts.last) else {
                Issue.record("Unexpected parts for \(id)")
                continue
            }
            #expect(skipping == ["ControlledUnet.mlmodelc/"])
            #expect(files.allSatisfy { $0.path.hasPrefix("SafetyChecker.mlmodelc/") })
        }
    }

    @Test func onlyTheSixBitModelsAreImportedFromFiles() {
        let imported = StableDiffusionModel.all.filter(\.isImportedFromFiles).map(\.id)

        #expect(imported == [.dreamShaper6Bit, .toonYou6Bit])
    }

    @Test func importNeedsTheModelFilesAndNotTheSafetyChecker() {
        let complete = StableDiffusionModel.requiredItems + ["SafetyChecker.mlmodelc"]

        #expect(StableDiffusionModel.missingItems(in: complete).isEmpty)
        #expect(StableDiffusionModel.missingItems(in: StableDiffusionModel.requiredItems).isEmpty)
        #expect(StableDiffusionModel.missingItems(in: ["Unet.mlmodelc", "merges.txt"])
            == ["TextEncoder.mlmodelc", "VAEDecoder.mlmodelc", "VAEEncoder.mlmodelc", "vocab.json"])
    }

    @Test(.dependencies { $0.keyValueStore = FakeKeyValueStore() })
    func selectionDefaultsToStableDiffusion15() {
        #expect(StableDiffusionModelSelection().value.id == .stableDiffusion15)

        StableDiffusionModelSelection().setValue(.dreamShaper)

        #expect(StableDiffusionModelSelection().value.id == .dreamShaper)
    }
}
