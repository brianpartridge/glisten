//
//  StorageUsage.swift
//  Glisten
//

import Foundation

/// The disk space that the app uses, by folder, for the debug menu. It also removes the items
/// that the app can make again: caches, temporary files, and model folders that are not
/// installed, for example a stopped download or import.
///
/// Core ML keeps the compiled form of each model for the Neural Engine in the caches. That
/// cache stays when the debug menu removes a model, so it can use many gigabytes.
public enum StorageUsage {
    public struct Item: Identifiable, Hashable, Sendable {
        /// The path from the app folder, for example "Library/Caches/com.apple.e5rt.e5bundlecache".
        public var path: String
        public var size: Int64
        /// True when `removeLeftovers()` removes the item.
        public var isRemovable: Bool

        public var id: String { path }
    }

    /// The folders that the list shows by their contents, and not as one item.
    static let expandedPaths: Set<String> = [
        "", "Library", "Library/Application Support", "Library/Application Support/Models",
        "Library/Caches", "tmp"
    ]

    static let modelsPath = "Library/Application Support/Models"

    /// The cache of generated images. Its own debug screen removes them.
    static let preparedImagesPath = "Library/Caches/PreparedImages"

    /// True when `removeLeftovers()` removes the item at `path`. `installed` has the folder
    /// names of the installed models.
    static func isRemovable(_ path: String, installed: Set<String>) -> Bool {
        if path.hasPrefix("tmp/") { return true }
        if path.hasPrefix("Library/Caches/") { return path != preparedImagesPath }
        if path.hasPrefix(modelsPath + "/") {
            return !installed.contains(String(path.dropFirst(modelsPath.count + 1)))
        }
        return false
    }

    /// Measures the app folders, largest first. It reads each file, so call it off the main actor.
    public static func items() -> [Item] {
        let installed = installedFolderNames()
        return leaves(of: "").map { path in
            Item(path: path, size: size(of: url(of: path)), isRemovable: isRemovable(path, installed: installed))
        }
        .sorted { $0.size > $1.size }
    }

    /// Removes each removable item, and gives the bytes that it removed. Do not call it while
    /// a model downloads or imports.
    @discardableResult
    public static func removeLeftovers() -> Int64 {
        var removed: Int64 = 0
        for item in items() where item.isRemovable {
            if (try? FileManager.default.removeItem(at: url(of: item.path))) != nil {
                removed += item.size
            }
        }
        return removed
    }

    // MARK: - Helpers

    private static var home: URL { URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory) }

    private static func url(of path: String) -> URL {
        path.isEmpty ? home : home.appending(path: path)
    }

    /// The paths to show: the contents of the expanded folders, and not the folders themselves.
    private static func leaves(of path: String) -> [String] {
        guard expandedPaths.contains(path) else { return [path] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url(of: path).path)) ?? []
        return names.flatMap { name in leaves(of: path.isEmpty ? name : "\(path)/\(name)") }
    }

    private static func installedFolderNames() -> Set<String> {
        Set(StableDiffusionModel.all.filter(\.isInstalled).map(\.id.rawValue))
    }

    /// The disk space of a file, or of a folder and all its contents.
    private static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        guard values.isDirectory == true else { return Int64(values.totalFileAllocatedSize ?? 0) }
        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let file = enumerator?.nextObject() as? URL {
            total += Int64((try? file.resourceValues(forKeys: keys))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
