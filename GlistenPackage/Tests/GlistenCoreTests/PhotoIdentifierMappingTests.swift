import Foundation
import Testing
@testable import GlistenCore

struct PhotoIdentifierMappingTests {
    @Test func identifierIsOnlyForFound() {
        #expect(PhotoIdentifierMapping.found("A").identifier == "A")
        #expect(PhotoIdentifierMapping.notFound.identifier == nil)
        #expect(PhotoIdentifierMapping.multipleFound(["A", "B"]).identifier == nil)
        #expect(PhotoIdentifierMapping.failed.identifier == nil)
    }

    @Test func failureMapsPhotosErrorCodes() {
        #expect(PhotoIdentifierMapping.failure(photosErrorCode: 3201) == .notFound)
        #expect(PhotoIdentifierMapping.failure(photosErrorCode: 3202, localIdentifiers: ["A", "B"]) == .multipleFound(["A", "B"]))
        #expect(PhotoIdentifierMapping.failure(photosErrorCode: 3301) == .failed)
        #expect(PhotoIdentifierMapping.failure(photosErrorCode: -1) == .failed)
    }

    @Test func failureInAnotherDomainIsFailed() {
        #expect(PhotoIdentifierMapping.failure(photosErrorCode: nil) == .failed)
    }

    @Test func completeGivesOneEntryForEachIdentifier() {
        let result = PhotoIdentifierMapping.complete(
            ["A": .found("cloud-A"), "B": .notFound, "extra": .found("cloud-extra")],
            for: ["A", "B", "C", "A"]
        )
        #expect(result == ["A": .found("cloud-A"), "B": .notFound, "C": .failed])
    }

    @Test func completeOfNoIdentifiersIsEmpty() {
        #expect(PhotoIdentifierMapping.complete(["A": .found("cloud-A")], for: []).isEmpty)
    }
}

@MainActor
struct FakePhotoServiceMappingTests {
    @Test func localToCloudUsesTheTable() async {
        let service = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-A": "cloud-A"])

        let result = await service.cloudIdentifiers(forLocalIdentifiers: ["local-A", "local-B"])

        #expect(result == ["local-A": .found("cloud-A"), "local-B": .notFound])
    }

    @Test func cloudToLocalUsesTheTable() async {
        let service = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-A": "cloud-A"])

        let result = await service.localIdentifiers(forCloudIdentifiers: ["cloud-A", "cloud-B"])

        #expect(result == ["cloud-A": .found("local-A"), "cloud-B": .notFound])
    }

    @Test func aRoundTripGivesTheSameLocalIdentifier() async throws {
        let service = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-A": "cloud-A", "local-B": "cloud-B"])

        let toCloud = await service.cloudIdentifiers(forLocalIdentifiers: ["local-A", "local-B"])
        let cloudIdentifiers = try ["local-A", "local-B"].map { try #require(toCloud[$0]?.identifier) }
        let toLocal = await service.localIdentifiers(forCloudIdentifiers: cloudIdentifiers)

        #expect(cloudIdentifiers.map { toLocal[$0]?.identifier } == ["local-A", "local-B"])
    }

    @Test func twoLocalIdentifiersWithOneCloudIdentifierGiveMultipleFound() async {
        let service = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-B": "cloud-A", "local-A": "cloud-A"])

        let result = await service.localIdentifiers(forCloudIdentifiers: ["cloud-A"])

        #expect(result == ["cloud-A": .multipleFound(["local-A", "local-B"])])
    }

    @Test func failedMappingsWinOverTheTable() async {
        let service = FakePhotoService(
            cloudIdentifiersByLocalIdentifier: ["local-A": "cloud-A"],
            failedMappings: ["local-A": .failed, "cloud-A": .failed]
        )

        let toCloud = await service.cloudIdentifiers(forLocalIdentifiers: ["local-A"])
        let toLocal = await service.localIdentifiers(forCloudIdentifiers: ["cloud-A"])

        #expect(toCloud == ["local-A": .failed])
        #expect(toLocal == ["cloud-A": .failed])
    }

    @Test func emptyInputGivesEmptyResult() async {
        let service = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-A": "cloud-A"])

        #expect(await service.cloudIdentifiers(forLocalIdentifiers: []).isEmpty)
        #expect(await service.localIdentifiers(forCloudIdentifiers: []).isEmpty)
    }

    @Test func aRepeatedIdentifierGivesOneEntry() async {
        let service = FakePhotoService(cloudIdentifiersByLocalIdentifier: ["local-A": "cloud-A"])

        let result = await service.cloudIdentifiers(forLocalIdentifiers: ["local-A", "local-A"])

        #expect(result == ["local-A": .found("cloud-A")])
    }
}
