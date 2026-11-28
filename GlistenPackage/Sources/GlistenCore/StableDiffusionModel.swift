//
//  StableDiffusionModel.swift
//  Glisten
//

import Foundation

// MARK: - Model files

/// The files of Apple's 6-bit Stable Diffusion 1.5 model, compiled for the Neural Engine.
///
/// The app downloads each file from Hugging Face into `folder`. The folder is in Application
/// Support and is not in the backup. The model is ready when the marker file is there.
public enum StableDiffusionModel {
    /// The Hugging Face folder that has the compiled model.
    static let sourceURL = URL(string: "https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized")!
        .appending(path: "resolve/main/split_einsum_v2/compiled")

    /// The name of the file that shows that all files downloaded.
    static let markerName = "download-complete"

    /// Each file, with its size in bytes.
    static let files: [(path: String, size: Int64)] = {
        var files: [(String, Int64)] = [("merges.txt", 524_657), ("vocab.json", 862_328)]
        // The sizes of metadata.json, coremldata.bin, model.mil, and weights/weight.bin.
        let models: [(name: String, sizes: [Int64])] = [
            ("SafetyChecker", [4_339, 1_415, 374_111, 607_990_114]),
            ("TextEncoder", [2_771, 825, 208_229, 139_866_304]),
            ("Unet", [3_705, 1_207, 3_040_467, 645_167_616]),
            ("VAEDecoder", [2_472, 755, 181_386, 98_993_280]),
            ("VAEEncoder", [2_460, 761, 139_736, 68_338_112])
        ]
        let names = ["metadata.json", "coremldata.bin", "model.mil", "weights/weight.bin"]
        for model in models {
            let folder = "\(model.name).mlmodelc"
            files.append(("\(folder)/analytics/coremldata.bin", 207))
            for (name, size) in zip(names, model.sizes) {
                files.append(("\(folder)/\(name)", size))
            }
        }
        return files
    }()

    /// The size of all files, in bytes.
    public static var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }

    /// The folder that holds the model files.
    public static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Models/StableDiffusion15", directoryHint: .isDirectory)
    }

    /// True when all files downloaded.
    public static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: markerName).path)
    }

    /// Removes the model files.
    public static func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// "1.6 GB" or "250 MB".
    public static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Downloader

/// Downloads the Stable Diffusion model. One downloader lives for the whole app, so a
/// download continues when the debug menu closes. Keep the app open while it runs.
@MainActor @Observable
public final class StableDiffusionModelDownloader {
    public static let shared = StableDiffusionModelDownloader()

    public enum Status: Equatable, Sendable {
        case notInstalled
        case downloading(received: Int64, total: Int64)
        case installed
        case failed(String)
    }

    public private(set) var status: Status

    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var currentTask: URLSessionDownloadTask?

    init() {
        status = StableDiffusionModel.isInstalled ? .installed : .notInstalled
    }

    public var isDownloading: Bool { download != nil }

    /// Starts the download. Files that downloaded before are not downloaded again.
    public func startDownload() {
        guard download == nil else { return }
        status = .downloading(received: 0, total: StableDiffusionModel.totalSize)
        download = Task {
            defer {
                download = nil
                currentTask = nil
            }
            do {
                try await downloadAllFiles()
                status = .installed
            } catch is CancellationError {
                status = .notInstalled
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    public func cancelDownload() {
        download?.cancel()
        currentTask?.cancel()
    }

    public func removeModel() {
        cancelDownload()
        StableDiffusionModel.remove()
        status = .notInstalled
    }

    private func downloadAllFiles() async throws {
        let folder = StableDiffusionModel.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var backupFolder = folder
        try backupFolder.setResourceValues(values)

        let total = StableDiffusionModel.totalSize
        var received: Int64 = 0
        for file in StableDiffusionModel.files {
            try Task.checkCancellation()
            let destination = folder.appending(path: file.path)
            if Self.fileSize(at: destination) == file.size {
                received += file.size
                status = .downloading(received: received, total: total)
                continue
            }
            let alreadyReceived = received
            try await downloadFile(
                from: StableDiffusionModel.sourceURL.appending(path: file.path),
                to: destination
            ) { [weak self] bytes in
                self?.status = .downloading(received: alreadyReceived + bytes, total: total)
            }
            guard Self.fileSize(at: destination) == file.size else {
                throw URLError(.cannotDecodeContentData)
            }
            received += file.size
        }
        let marker = folder.appending(path: StableDiffusionModel.markerName)
        FileManager.default.createFile(atPath: marker.path, contents: nil)
    }

    /// Downloads one file. Calls `progress` with the bytes received, about two times a second.
    private func downloadFile(
        from source: URL,
        to destination: URL,
        progress: @escaping @MainActor (Int64) -> Void
    ) async throws {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let finished = AsyncStream<Result<Void, any Error>>.makeStream()
        let task = URLSession.shared.downloadTask(with: source) { location, response, error in
            let result: Result<Void, any Error>
            if let error {
                result = .failure(error)
            } else if let location, (response as? HTTPURLResponse)?.statusCode == 200 {
                // The system removes `location` when this closure returns, so move it now.
                result = Result {
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: location, to: destination)
                }
            } else {
                result = .failure(URLError(.badServerResponse))
            }
            finished.continuation.yield(result)
            finished.continuation.finish()
        }
        currentTask = task
        task.resume()

        let watcher = Task {
            while !Task.isCancelled {
                progress(task.countOfBytesReceived)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        defer { watcher.cancel() }
        for await result in finished.stream {
            try Task.checkCancellation()
            try result.get()
            return
        }
        throw CancellationError()
    }

    private nonisolated static func fileSize(at url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }
}
