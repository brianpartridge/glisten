//
//  DeepLinkTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenLogic

@MainActor
struct DeepLinkTests {
    @Test func parsesProfilePath() {
        let url = URL(string: "glisten:/profile/ABC123")!

        #expect(DeepLink.parse(url) == .profileDetail(identifier: "ABC123"))
    }

    @Test func parsesHostedProfilePath() {
        let url = URL(string: "glisten://foo/profile/abc123")!

        #expect(DeepLink.parse(url) == .profileDetail(identifier: "abc123"))
    }

    @Test func rejectsUnsupportedScheme() {
        let url = URL(string: "https://example.com/profile/abc123")!

        #expect(DeepLink.parse(url) == nil)
    }

    @Test func rejectsMissingIdentifier() {
        let url = URL(string: "glisten:/profile")!

        #expect(DeepLink.parse(url) == nil)
    }

    @Test func rejectsUnsupportedPath() {
        let url = URL(string: "glisten:/profiles/abc123")!

        #expect(DeepLink.parse(url) == nil)
    }

    @Test func urlStringUsesCanonicalProfilePath() {
        let deepLink = DeepLink.profileDetail(identifier: "abc123")

        #expect(deepLink.urlString == "glisten:/profile/abc123")
    }
}
