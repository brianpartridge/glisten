//
//  ModelFolderImport.swift
//  Glisten
//

import Foundation

/// Copies a converted Stable Diffusion model folder, for example from iCloud Drive, into the
/// folder of a model. The debug menu uses it for the models that the app does not download.
enum ModelFolderImport {
    /// Copies the model files from `source` to `folder`, one file at a time. A coordinated read
    /// makes iCloud Drive download each file before the copy. Calls `progress` with the bytes
    /// copied and the bytes in all.
    static func copy(
        from source: URL,
        to folder: URL,
        cancelled: CancellationFlag,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }

        let manager = FileManager.default
        let root = try modelRoot(in: source)
        let files = try self.files(in: root)
        let total = files.reduce(0) { $0 + $1.size }

        // Copy to a new folder, then replace the model folder, so that a stopped import leaves nothing.
        let staging = folder.deletingLastPathComponent().appending(path: folder.lastPathComponent + ".import")
        try? manager.removeItem(at: staging)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }
        var received: Int64 = 0
        progress(0, total)
        for file in files {
            if cancelled.isSet { throw CancellationError() }
            try copyFile(from: root.appending(path: file.path), to: staging.appending(path: file.path))
            received += file.size
            progress(received, total)
        }

        manager.createFile(atPath: staging.appending(path: StableDiffusionModel.markerName).path, contents: nil)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var stagingFolder = staging
        try stagingFolder.setResourceValues(values)
        try? manager.removeItem(at: folder)
        try manager.moveItem(at: staging, to: folder)
    }

    /// The folder with the model files: `source`, or its "Resources" folder, which the Mac
    /// converter makes.
    static func modelRoot(in source: URL) throws -> URL {
        let manager = FileManager.default
        let resources = source.appending(path: "Resources", directoryHint: .isDirectory)
        let root = manager.fileExists(atPath: resources.appending(path: "Unet.mlmodelc").path) ? resources : source
        let names = (try? manager.contentsOfDirectory(atPath: root.path)) ?? []
        let missing = StableDiffusionModel.missingItems(in: names)
        guard missing.isEmpty else {
            throw ImageGenerationError.failed(
                "The folder is not a converted model. It has no \(missing.joined(separator: ", "))."
            )
        }
        return root
    }

    /// The files in `root` and its folders, with their paths from `root` and their sizes.
    private static func files(in root: URL) throws -> [(path: String, size: Int64)] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
        var files: [(path: String, size: Int64)] = []
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys)
        let rootPath = root.standardizedFileURL.path + "/"
        while let url = enumerator?.nextObject() as? URL {
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isDirectory != true else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(rootPath.count))
            files.append((path, Int64(values.fileSize ?? 0)))
        }
        return files
    }

    private static func copyFile(from source: URL, to destination: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do { try manager.copyItem(at: url, to: destination) } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
    }
}
