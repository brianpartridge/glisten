//
//  StorageUsageTests.swift
//  GlistenTests
//

import Testing
@testable import GlistenCore

/// Tests only the rules, so the tests touch no files.
struct StorageUsageTests {
    private let installed: Set<String> = ["StableDiffusion15", "ToonYou6SixBit"]

    @Test func cachesAndTemporaryFilesAreRemovable() {
        #expect(StorageUsage.isRemovable("Library/Caches/com.apple.e5rt.e5bundlecache", installed: installed))
        #expect(StorageUsage.isRemovable("tmp/download.tmp", installed: installed))
    }

    @Test func cachedImagesAreNotRemovable() {
        #expect(!StorageUsage.isRemovable("Library/Caches/PreparedImages", installed: installed))
    }

    @Test func onlyModelFoldersThatAreNotInstalledAreRemovable() {
        let models = "Library/Application Support/Models/"
        #expect(!StorageUsage.isRemovable(models + "StableDiffusion15", installed: installed))
        #expect(!StorageUsage.isRemovable(models + "ToonYou6SixBit", installed: installed))
        #expect(StorageUsage.isRemovable(models + "ToonYou6SixBit.import", installed: installed))
        #expect(StorageUsage.isRemovable(models + "DreamShaper8", installed: installed))
    }

    @Test func appDataIsNotRemovable() {
        #expect(!StorageUsage.isRemovable("Documents", installed: installed))
        #expect(!StorageUsage.isRemovable("Library/Application Support/default.store", installed: installed))
        #expect(!StorageUsage.isRemovable("Library/Preferences", installed: installed))
    }
}
