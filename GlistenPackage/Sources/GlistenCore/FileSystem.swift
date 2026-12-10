//
//  FileSystem.swift
//  Glisten
//

import Dependencies
import Foundation
import Synchronization

/// The file operations of the backup, prune, and import code.
///
/// Reach it with `@Dependency(\.fileSystem)`. The live value is `RealFileSystem`. Tests and
/// previews get a new, empty `FakeFileSystem`, so a test writes no file unless it sets
/// `RealFileSystem`. SQLite opens its own files, so `VACUUM INTO`, the page copy, and the open
/// of a staged copy always need a real file. See "Backup packages" in AGENTS.md.
///
/// A conformer must be safe to call from any thread, because the safety backup runs on the
/// database queue. A requirement that throws gives the error of the file operation and leaves
/// the caller to stop or to log it.
public protocol FileSystem: Sendable {
    /// True when an item is at `url`. A symbolic link is followed.
    func fileExists(at url: URL) -> Bool
    /// True when a folder is at `url`. A symbolic link is followed.
    func directoryExists(at url: URL) -> Bool
    /// True when a regular file is at `url`. A symbolic link is not followed, so a link to a
    /// file gives false. Throws when no item is at `url`.
    func isRegularFile(at url: URL) throws -> Bool
    /// The bytes of the file at `url`.
    func contents(of url: URL) throws -> Data
    /// Writes `data` to a file at `url` in one step. The folder must exist.
    func write(_ data: Data, to url: URL) throws
    /// The names of the items in the folder at `url`, in no fixed order.
    func contentsOfDirectory(at url: URL) throws -> [String]
    /// Makes a folder at `url`. With `withIntermediateDirectories` false, the parent must
    /// exist and the folder must not.
    func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws
    /// Copies the item at `source` and all its contents to `destination`, which must not exist.
    /// A symbolic link is copied as a link.
    func copyItem(at source: URL, to destination: URL) throws
    /// Removes the item at `url` and all its contents.
    func removeItem(at url: URL) throws
}

// MARK: - Real

/// The file system of the device, through `FileManager.default`.
public struct RealFileSystem: FileSystem {
    public init() {}

    private var manager: FileManager { .default }

    public func fileExists(at url: URL) -> Bool {
        manager.fileExists(atPath: url.path)
    }

    public func directoryExists(at url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return manager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func isRegularFile(at url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        return values.isSymbolicLink != true && values.isRegularFile == true
    }

    public func contents(of url: URL) throws -> Data {
        try Data(contentsOf: url, options: .mappedIfSafe)
    }

    public func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }

    public func contentsOfDirectory(at url: URL) throws -> [String] {
        try manager.contentsOfDirectory(atPath: url.path)
    }

    public func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws {
        try manager.createDirectory(at: url, withIntermediateDirectories: withIntermediateDirectories)
    }

    public func copyItem(at source: URL, to destination: URL) throws {
        try manager.copyItem(at: source, to: destination)
    }

    public func removeItem(at url: URL) throws {
        try manager.removeItem(at: url)
    }
}

// MARK: - Fake

/// A file system in memory, for tests and previews.
///
/// It starts with only the root folder `/`. It follows a symbolic link only as the last
/// component of a path. SQLite cannot open a file in it.
public final class FakeFileSystem: FileSystem {
    public enum Node: Equatable, Sendable {
        case file(Data)
        case directory
        case symbolicLink(URL)
    }

    public enum Error: Swift.Error, Equatable {
        case noSuchItem(String)
        case itemExists(String)
        case notADirectory(String)
        case isADirectory(String)
    }

    private let nodes = Mutex<[String: Node]>(["/": .directory])

    public init() {}

    /// The item at `url`, with no link followed. Nil when there is none.
    public func node(at url: URL) -> Node? {
        nodes.withLock { $0[Self.key(url)] }
    }

    /// Makes a symbolic link at `url` that points to `destination`.
    public func createSymbolicLink(at url: URL, withDestinationURL destination: URL) throws {
        try nodes.withLock { nodes in
            let key = Self.key(url)
            try Self.requireParentDirectory(of: key, in: nodes)
            guard nodes[key] == nil else { throw Error.itemExists(key) }
            nodes[key] = .symbolicLink(destination)
        }
    }

    public func fileExists(at url: URL) -> Bool {
        nodes.withLock { Self.resolvedNode(Self.key(url), in: $0) != nil }
    }

    public func directoryExists(at url: URL) -> Bool {
        nodes.withLock { Self.resolvedNode(Self.key(url), in: $0) == .directory }
    }

    public func isRegularFile(at url: URL) throws -> Bool {
        try nodes.withLock { nodes in
            let key = Self.key(url)
            guard let node = nodes[key] else { throw Error.noSuchItem(key) }
            if case .file = node { return true }
            return false
        }
    }

    public func contents(of url: URL) throws -> Data {
        try nodes.withLock { nodes in
            let key = Self.key(url)
            switch Self.resolvedNode(key, in: nodes) {
            case .file(let data): return data
            case .directory: throw Error.isADirectory(key)
            case .symbolicLink, nil: throw Error.noSuchItem(key)
            }
        }
    }

    public func write(_ data: Data, to url: URL) throws {
        try nodes.withLock { nodes in
            let key = Self.key(url)
            try Self.requireParentDirectory(of: key, in: nodes)
            if nodes[key] == .directory { throw Error.isADirectory(key) }
            nodes[key] = .file(data)
        }
    }

    public func contentsOfDirectory(at url: URL) throws -> [String] {
        try nodes.withLock { nodes in
            let key = Self.resolvedKey(Self.key(url), in: nodes)
            guard let node = nodes[key] else { throw Error.noSuchItem(key) }
            guard node == .directory else { throw Error.notADirectory(key) }
            return nodes.keys
                .filter { $0 != "/" && Self.parentKey(of: $0) == key }
                .map { String($0.split(separator: "/").last ?? "") }
                .sorted()
        }
    }

    public func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws {
        try nodes.withLock { nodes in
            try Self.createDirectory(Self.key(url), intermediate: withIntermediateDirectories, in: &nodes)
        }
    }

    public func copyItem(at source: URL, to destination: URL) throws {
        try nodes.withLock { nodes in
            let from = Self.key(source)
            let to = Self.key(destination)
            guard nodes[from] != nil else { throw Error.noSuchItem(from) }
            guard nodes[to] == nil else { throw Error.itemExists(to) }
            try Self.requireParentDirectory(of: to, in: nodes)
            for (key, node) in nodes where key == from || key.hasPrefix(from + "/") {
                nodes[to + key.dropFirst(from.count)] = node
            }
        }
    }

    public func removeItem(at url: URL) throws {
        try nodes.withLock { nodes in
            let key = Self.key(url)
            guard key != "/", nodes[key] != nil else { throw Error.noSuchItem(key) }
            for item in nodes.keys where item == key || item.hasPrefix(key + "/") {
                nodes[item] = nil
            }
        }
    }

    // MARK: Paths

    /// The standard path of `url`, with no trailing slash.
    private static func key(_ url: URL) -> String {
        var path = url.standardizedFileURL.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        return path.isEmpty ? "/" : path
    }

    private static func parentKey(of key: String) -> String {
        guard let slash = key.lastIndex(of: "/"), slash != key.startIndex else { return "/" }
        return String(key[..<slash])
    }

    /// `key` with each symbolic link in its last component followed.
    private static func resolvedKey(_ key: String, in nodes: [String: Node]) -> String {
        var key = key
        var seen: Set<String> = []
        while case .symbolicLink(let destination) = nodes[key], seen.insert(key).inserted {
            key = Self.key(destination)
        }
        return key
    }

    private static func resolvedNode(_ key: String, in nodes: [String: Node]) -> Node? {
        nodes[resolvedKey(key, in: nodes)]
    }

    private static func requireParentDirectory(of key: String, in nodes: [String: Node]) throws {
        let parent = parentKey(of: key)
        switch resolvedNode(parent, in: nodes) {
        case .directory: return
        case nil: throw Error.noSuchItem(parent)
        default: throw Error.notADirectory(parent)
        }
    }

    private static func createDirectory(_ key: String, intermediate: Bool, in nodes: inout [String: Node]) throws {
        if let node = resolvedNode(key, in: nodes) {
            guard intermediate, node == .directory else { throw Error.itemExists(key) }
            return
        }
        let parent = parentKey(of: key)
        if intermediate, resolvedNode(parent, in: nodes) == nil {
            try createDirectory(parent, intermediate: true, in: &nodes)
        }
        try requireParentDirectory(of: key, in: nodes)
        nodes[key] = .directory
    }
}

// MARK: - Dependency registration

private enum FileSystemKey: DependencyKey {
    static var liveValue: any FileSystem { RealFileSystem() }
    static var testValue: any FileSystem { FakeFileSystem() }
    static var previewValue: any FileSystem { FakeFileSystem() }
}

extension DependencyValues {
    public var fileSystem: any FileSystem {
        get { self[FileSystemKey.self] }
        set { self[FileSystemKey.self] = newValue }
    }
}
