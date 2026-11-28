//
//  PhotoDescriptionTests.swift
//  GlistenTests
//

import Foundation
import Testing
@testable import GlistenCore

/// Foundation Models does not run in tests, so these tests check the text around it.
struct PhotoDescriptionTests {
    @Test func descriptionGoesInFrontOfTheStyleWords() {
        let settings = StableDiffusionSettings(prompt: "cartoon style")

        #expect(settings.fullPrompt(description: "a dog on a beach") == "a dog on a beach, cartoon style")
        #expect(settings.fullPrompt(description: nil) == "cartoon style")
        #expect(settings.fullPrompt(description: "") == "cartoon style")
        #expect(StableDiffusionSettings(prompt: "").fullPrompt(description: "a dog") == "a dog")
    }

    @Test func settingsDescribeThePhotoByDefault() {
        #expect(StableDiffusionSettings.defaults(for: .sketch).describesPhoto)
    }

    @Test func settingsOfAnOlderBuildDescribeThePhoto() throws {
        let json = """
            {"prompt":"p","negativePrompt":"n","strength":0.5,"guidanceScale":6.5,"stepCount":30}
            """

        let settings = try JSONDecoder().decode(StableDiffusionSettings.self, from: Data(json.utf8))

        #expect(settings.describesPhoto)
        #expect(settings.seed == nil)
    }

    @Test func settingsKeepTheDescribeSwitch() throws {
        let settings = StableDiffusionSettings(prompt: "p", seed: 7, describesPhoto: false)

        let decoded = try JSONDecoder().decode(
            StableDiffusionSettings.self, from: JSONEncoder().encode(settings)
        )

        #expect(decoded == settings)
    }

    @Test func descriptionIsOneShortLineWithoutQuotes() {
        #expect(PhotoDescriber.cleaned("\"A girl and a dog on a beach.\"\nMore text") == "A girl and a dog on a beach")
        let long = Array(repeating: "word", count: 30).joined(separator: " ")
        #expect(PhotoDescriber.cleaned(long).split(separator: " ").count == PhotoDescriber.maximumWords)
        #expect(PhotoDescriber.cleaned("").isEmpty)
    }
}
