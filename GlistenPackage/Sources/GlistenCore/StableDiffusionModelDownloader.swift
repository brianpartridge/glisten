//
//  StableDiffusionModelDownloader.swift
//  Glisten
//

import Foundation

/// Downloads Stable Diffusion models, one at a time. One downloader lives for the whole app,
/// so a download continues when the debug menu closes. Keep the app open while it runs.
///
/// A download skips each file that is already complete, so Try Again continues a download
/// that stopped. From a zip, it downloads only the files that the model needs, with HTTP range
/// requests, and inflates each one in the model folder.
@MainActor @Observable
public final class StableDiffusionModelDownloader {
    public static let shared = StableDiffusionModelDownloader()

    public enum Status: Equatable, Sendable {
        case notInstalled
        case downloading(received: Int64, total: Int64)
        case installed
        case failed(String)
    }

    public private(set) var statuses: [StableDiffusionModel.Key: Status] = [:]
    /// The model that downloads now.
    public private(set) var downloadingID: StableDiffusionModel.Key?

    @ObservationIgnored private var download: Task<Void, Never>?
    @ObservationIgnored private var currentTask: URLSessionDownloadTask?

    init() {
        for model in StableDiffusionModel.all {
            statuses[model.id] = model.isInstalled ? .installed : .notInstalled
        }
    }

    public var isDownloading: Bool { download != nil }

    public func status(of id: StableDiffusionModel.Key) -> Status {
        statuses[id] ?? .notInstalled
    }

    /// Starts the download of the model. Does nothing while another model downloads.
    public func startDownload(_ id: StableDiffusionModel.Key) {
        guard download == nil else { return }
        let model = StableDiffusionModel.model(id)
        downloadingID = id
        statuses[id] = .downloading(received: 0, total: model.approximateSize)
        download = Task {
            defer {
                download = nil
                currentTask = nil
                downloadingID = nil
            }
            do {
                try await install(model)
                statuses[id] = .installed
            } catch is CancellationError {
                statuses[id] = .notInstalled
            } catch {
                statuses[id] = .failed(error.localizedDescription)
            }
        }
    }

    /// Starts to copy a converted model folder into the model folder. `source` is a folder that
    /// the person selects in Files, for example in iCloud Drive. It can be the folder with the
    /// model files, or a folder with a "Resources" folder that has them. Does nothing while
    /// another model downloads.
    public func startImport(_ id: StableDiffusionModel.Key, from source: URL) {
        guard download == nil else { return }
        let model = StableDiffusionModel.model(id)
        downloadingID = id
        statuses[id] = .downloading(received: 0, total: model.approximateSize)
        download = Task {
            defer {
                download = nil
                downloadingID = nil
            }
            do {
                try await importModel(model, from: source)
                statuses[id] = .installed
            } catch is CancellationError {
                statuses[id] = .notInstalled
            } catch {
                statuses[id] = .failed(error.localizedDescription)
            }
        }
    }

    public func cancelDownload() {
        download?.cancel()
        currentTask?.cancel()
    }

    public func removeModel(_ id: StableDiffusionModel.Key) {
        if downloadingID == id { cancelDownload() }
        StableDiffusionModel.model(id).remove()
        statuses[id] = .notInstalled
    }

    // MARK: - Install

    /// One file to download: a whole file, or one entry of a zip.
    private struct Job {
        var destination: URL
        var size: Int64
        var downloadSize: Int64
        var source: JobSource
    }

    private func install(_ model: StableDiffusionModel) async throws {
        let folder = model.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var backupFolder = folder
        try backupFolder.setResourceValues(values)

        var jobs: [Job] = []
        for part in model.parts {
            jobs += try await self.jobs(for: part, in: folder)
        }
        let total = jobs.reduce(0) { $0 + $1.downloadSize }
        var received: Int64 = 0
        statuses[model.id] = .downloading(received: 0, total: total)
        for job in jobs {
            try Task.checkCancellation()
            if Self.fileSize(at: job.destination) != job.size {
                let alreadyReceived = received
                try await run(job) { [weak self] bytes in
                    self?.statuses[model.id] = .downloading(received: alreadyReceived + bytes, total: total)
                }
                guard Self.fileSize(at: job.destination) == job.size else {
                    throw URLError(.cannotDecodeContentData)
                }
            }
            received += job.downloadSize
            statuses[model.id] = .downloading(received: received, total: total)
        }
        let marker = folder.appending(path: StableDiffusionModel.markerName)
        FileManager.default.createFile(atPath: marker.path, contents: nil)
    }

    private func jobs(for part: StableDiffusionModel.Part, in folder: URL) async throws -> [Job] {
        switch part {
        case let .files(base, files):
            return files.map { file in
                Job(
                    destination: folder.appending(path: file.path), size: file.size,
                    downloadSize: file.size, source: .file(base.appending(path: file.path))
                )
            }
        case let .zip(url, zipFolder, skipping):
            let prefix = zipFolder + "/"
            return try await zipEntries(at: url).compactMap { entry in
                guard !entry.isFolder, entry.name.hasPrefix(prefix) else { return nil }
                let path = String(entry.name.dropFirst(prefix.count))
                guard !skipping.contains(where: path.hasPrefix) else { return nil }
                return Job(
                    destination: folder.appending(path: path), size: entry.uncompressedSize,
                    downloadSize: entry.compressedSize, source: .zipEntry(url, entry)
                )
            }
        }
    }

    private func run(_ job: Job, progress: @escaping @MainActor (Int64) -> Void) async throws {
        switch job.source {
        case .file(let url):
            try await downloadFile(URLRequest(url: url), to: job.destination, progress: progress)
        case let .zipEntry(url, entry):
            let header = try await data(at: url, range: entry.localHeaderOffset...(entry.localHeaderOffset + 29))
            let start = try RemoteZip.dataOffset(of: entry, localHeader: header)
            let compressed = job.destination.appendingPathExtension("part")
            defer { try? FileManager.default.removeItem(at: compressed) }
            var request = URLRequest(url: url)
            request.setValue("bytes=\(start)-\(start + entry.compressedSize - 1)", forHTTPHeaderField: "Range")
            try await downloadFile(request, to: compressed, progress: progress)
            try await Self.extract(compressed, method: entry.method, to: job.destination)
        }
    }

    // MARK: - Import

    private func importModel(_ model: StableDiffusionModel, from source: URL) async throws {
        let id = model.id
        let folder = model.folder
        let cancelled = CancellationFlag()
        try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                try ModelFolderImport.copy(from: source, to: folder, cancelled: cancelled) { received, total in
                    Task { @MainActor [weak self] in
                        self?.statuses[id] = .downloading(received: received, total: total)
                    }
                }
            }.value
        } onCancel: {
            cancelled.set()
        }
    }

    // MARK: - Zip

    private func zipEntries(at url: URL) async throws -> [RemoteZip.Entry] {
        var request = URLRequest(url: url)
        request.setValue("bytes=-\(RemoteZip.tailLength)", forHTTPHeaderField: "Range")
        let (tail, response) = try await URLSession.shared.data(for: request)
        // "Content-Range: bytes 100-199/200" gives the size of the zip.
        guard let range = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Range"),
              let fileSize = range.split(separator: "/").last.flatMap({ Int64($0) }) else {
            throw URLError(.badServerResponse)
        }
        let directory = try RemoteZip.directoryLocation(tail: tail, fileSize: fileSize)
        let data = try await data(at: url, range: directory.offset...(directory.offset + directory.size - 1))
        return try RemoteZip.entries(inDirectory: data)
    }

    private func data(at url: URL, range: ClosedRange<Int64>) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 206, data.count == range.count else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    /// Inflates or moves the downloaded entry to `destination`, off the main actor.
    private nonisolated static func extract(_ source: URL, method: UInt16, to destination: URL) async throws {
        try await Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: destination)
            switch method {
            case 0:
                try FileManager.default.moveItem(at: source, to: destination)
            case 8:
                FileManager.default.createFile(atPath: destination.path, contents: nil)
                let input = try FileHandle(forReadingFrom: source)
                let output = try FileHandle(forWritingTo: destination)
                defer {
                    try? input.close()
                    try? output.close()
                }
                try RemoteZip.inflate(
                    read: { try input.read(upToCount: 4 << 20).flatMap { $0.isEmpty ? nil : $0 } },
                    write: { try output.write(contentsOf: $0) }
                )
            default:
                throw RemoteZip.ZipError.unsupportedMethod(method)
            }
        }.value
    }

    // MARK: - Download

    /// Downloads one file. Calls `progress` with the bytes received, about two times a second.
    private func downloadFile(
        _ request: URLRequest,
        to destination: URL,
        progress: @escaping @MainActor (Int64) -> Void
    ) async throws {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let finished = AsyncStream<Result<Void, any Error>>.makeStream()
        let task = URLSession.shared.downloadTask(with: request) { location, response, error in
            let result: Result<Void, any Error>
            let status = (response as? HTTPURLResponse)?.statusCode
            if let error {
                result = .failure(error)
            } else if let location, status == 200 || status == 206 {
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

/// Where the data of a download job comes from.
private enum JobSource {
    case file(URL)
    case zipEntry(URL, RemoteZip.Entry)
}
