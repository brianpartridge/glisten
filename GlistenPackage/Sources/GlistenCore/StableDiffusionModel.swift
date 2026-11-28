//
//  StableDiffusionModel.swift
//  Glisten
//

import Dependencies
import Foundation

/// A Stable Diffusion model that the app can download from Hugging Face, compiled for the
/// Neural Engine.
///
/// Each model has its own folder in Application Support. The folder is not in the backup. A
/// model is ready when its marker file is there. The debug menu downloads the models, and
/// `StableDiffusionModelSelection` stores the model that generations use.
public struct StableDiffusionModel: Identifiable, Hashable, Sendable {
    /// Stored in `keyValueStore`, and the name of the model folder, so do not rename them.
    public enum Key: String, CaseIterable, Sendable {
        case stableDiffusion15 = "StableDiffusion15"
        case toonYou = "ToonYou5"
        case dreamShaper = "DreamShaper8"
        case dreamShaper6Bit = "DreamShaper8SixBit"
        case toonYou6Bit = "ToonYou6SixBit"
    }

    struct File: Hashable, Sendable {
        var path: String
        var size: Int64
    }

    /// A part of a model download.
    enum Part: Hashable, Sendable {
        /// Files in a folder on the server.
        case files(base: URL, files: [File])
        /// The files in `folder` inside a zip on the server, except the paths that start with
        /// one of `skipping`. The paths in the model folder do not have the `folder` prefix.
        case zip(url: URL, folder: String, skipping: [String])
    }

    public let id: Key
    public let title: String
    public let summary: String
    /// The download size, before the app reads the zip. The progress uses the real size.
    public let approximateSize: Int64
    /// Empty for a model that the app imports from Files, and does not download.
    let parts: [Part]

    /// True when the debug menu imports the model folder from Files, for example from iCloud Drive.
    public var isImportedFromFiles: Bool { parts.isEmpty }

    /// The files and folders that an imported model folder must have.
    static let requiredItems = [
        "TextEncoder.mlmodelc", "Unet.mlmodelc", "VAEDecoder.mlmodelc", "VAEEncoder.mlmodelc",
        "merges.txt", "vocab.json"
    ]

    /// The name of the file that shows that all files downloaded.
    static let markerName = "download-complete"

    /// The folder that holds the model files.
    public var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Models/\(id.rawValue)", directoryHint: .isDirectory)
    }

    /// True when all files downloaded.
    public var isInstalled: Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: Self.markerName).path)
    }

    /// The required items that are not in `names`, the contents of a folder to import.
    static func missingItems(in names: [String]) -> [String] {
        requiredItems.filter { !names.contains($0) }
    }

    /// Removes the model files.
    public func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// "1.6 GB" or "250 MB".
    public static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Catalog

extension StableDiffusionModel {
    public static let all: [StableDiffusionModel] = [
        stableDiffusion15, dreamShaper6Bit, toonYou6Bit, toonYou, dreamShaper
    ]

    public static func model(_ id: Key) -> StableDiffusionModel {
        all.first { $0.id == id } ?? stableDiffusion15
    }

    /// Apple's 6-bit Stable Diffusion 1.5.
    static let stableDiffusion15 = StableDiffusionModel(
        id: .stableDiffusion15,
        title: "SD 1.5",
        summary: "Apple's 6-bit Stable Diffusion 1.5. Trained mostly on photos.",
        approximateSize: 1_565_708_085,
        parts: [.files(
            base: appleBaseURL,
            files: appleFiles(for: ["SafetyChecker", "TextEncoder", "Unet", "VAEDecoder", "VAEEncoder"])
        )]
    )

    /// DreamShaper 8, converted on a Mac to 6 bits for the newer Neural Engine layout.
    static let dreamShaper6Bit = StableDiffusionModel(
        id: .dreamShaper6Bit,
        title: "DreamShaper 6-bit",
        summary: "DreamShaper 8 in 6 bits. As small and fast as SD 1.5. "
            + "Import the converted model folder from Files.",
        approximateSize: 1_600_000_000,
        parts: []
    )

    /// ToonYou beta 6, converted on a Mac to 6 bits for the newer Neural Engine layout.
    static let toonYou6Bit = StableDiffusionModel(
        id: .toonYou6Bit,
        title: "ToonYou 6-bit",
        summary: "ToonYou beta 6 in 6 bits. As small and fast as SD 1.5. "
            + "Import the converted model folder from Files.",
        approximateSize: 1_600_000_000,
        parts: []
    )

    /// ToonYou beta 5: a 2D cartoon look. 16-bit.
    static let toonYou = StableDiffusionModel(
        id: .toonYou,
        title: "ToonYou 16-bit",
        summary: "ToonYou beta 5. A 2D cartoon look with clean lines and bright colors.",
        approximateSize: 2_590_000_000,
        parts: communityParts(
            repository: "coreml-toonYou-beta5pruned_cn",
            zipPath: "split_einsum/toonYou-beta5pruned_split-einsum_cn.zip",
            folder: "toonYou-beta5pruned_split-einsum_cn"
        )
    )

    /// DreamShaper 8: a painted illustration look. 16-bit.
    static let dreamShaper = StableDiffusionModel(
        id: .dreamShaper,
        title: "DreamShaper 16-bit",
        summary: "DreamShaper 8. A painted illustration look that follows many styles.",
        approximateSize: 2_590_000_000,
        parts: communityParts(
            repository: "cormel-DreamShaper-v8_cn",
            zipPath: "split_einsum/DreamShaper-v8_split-einsum_cn.zip",
            folder: "DreamShaper-v8_split-einsum_cn"
        )
    )

    /// The folder of Apple's compiled model on Hugging Face.
    static let appleBaseURL = URL(string: "https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized")!
        .appending(path: "resolve/main/split_einsum_v2/compiled")

    /// A community model from a zip, without the ControlNet U-Net, which the app does not use
    /// yet. The zips have no safety checker, so the app adds Apple's. It works with each
    /// Stable Diffusion 1.5 model, because it checks only the result image.
    static func communityParts(repository: String, zipPath: String, folder: String) -> [Part] {
        let zipURL = URL(string: "https://huggingface.co/coreml-community")!
            .appending(path: "\(repository)/resolve/main/\(zipPath)")
        return [
            .zip(url: zipURL, folder: folder, skipping: ["ControlledUnet.mlmodelc/"]),
            .files(base: appleBaseURL, files: appleFiles(for: ["SafetyChecker"]))
        ]
    }

    /// The files of the named models of Apple's compiled Stable Diffusion 1.5, with their sizes.
    static func appleFiles(for names: [String]) -> [File] {
        // The sizes of metadata.json, coremldata.bin, model.mil, and weights/weight.bin.
        let sizes: [String: [Int64]] = [
            "SafetyChecker": [4_339, 1_415, 374_111, 607_990_114],
            "TextEncoder": [2_771, 825, 208_229, 139_866_304],
            "Unet": [3_705, 1_207, 3_040_467, 645_167_616],
            "VAEDecoder": [2_472, 755, 181_386, 98_993_280],
            "VAEEncoder": [2_460, 761, 139_736, 68_338_112]
        ]
        let fileNames = ["metadata.json", "coremldata.bin", "model.mil", "weights/weight.bin"]
        var files: [File] = []
        if names.contains("TextEncoder") {
            files += [File(path: "merges.txt", size: 524_657), File(path: "vocab.json", size: 862_328)]
        }
        for name in names {
            let folder = "\(name).mlmodelc"
            files.append(File(path: "\(folder)/analytics/coremldata.bin", size: 207))
            for (fileName, size) in zip(fileNames, sizes[name] ?? []) {
                files.append(File(path: "\(folder)/\(fileName)", size: size))
            }
        }
        return files
    }
}

// MARK: - Selection

/// The model that Stable Diffusion generations use. The debug menu sets it. Kept across
/// launches in `keyValueStore`. The default is SD 1.5.
public struct StableDiffusionModelSelection: Sendable {
    static let key = "debug.stableDiffusionModel"

    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    public var value: StableDiffusionModel {
        let id = keyValueStore.data(forKey: Self.key)
            .flatMap { String(bytes: $0, encoding: .utf8) }
            .flatMap(StableDiffusionModel.Key.init(rawValue:))
        return .model(id ?? .stableDiffusion15)
    }

    public func setValue(_ id: StableDiffusionModel.Key) {
        if id == .stableDiffusion15 {
            keyValueStore.removeValue(forKey: Self.key)
        } else {
            keyValueStore.set(Data(id.rawValue.utf8), forKey: Self.key)
        }
    }
}
