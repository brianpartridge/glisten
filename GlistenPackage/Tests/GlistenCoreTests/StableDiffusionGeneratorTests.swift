//
//  StableDiffusionGeneratorTests.swift
//  GlistenTests
//

import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
@testable import GlistenCore

/// The model is too large for tests, so these tests check only the parts around it.
@MainActor
struct StableDiffusionGeneratorTests {
    /// A 120 x 80 JPEG, made in memory.
    private func seedImage() throws -> Data {
        let image = CIImage(color: CIColor(red: 0.9, green: 0.3, blue: 0.2))
            .cropped(to: CGRect(x: 0, y: 0, width: 120, height: 80))
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CIContext().jpegRepresentation(of: image, colorSpace: colorSpace))
    }

    @Test func seedBecomesASquareOfTheModelSize() throws {
        let image = try #require(StableDiffusionGenerator.squareImage(from: try seedImage(), side: 512))

        #expect(image.width == 512)
        #expect(image.height == 512)
    }

    @Test func invalidSeedGivesNoImage() {
        #expect(StableDiffusionGenerator.squareImage(from: Data("not an image".utf8), side: 512) == nil)
    }

    @Test func jpegDataCanBeRead() throws {
        let image = try #require(StableDiffusionGenerator.squareImage(from: try seedImage(), side: 64))
        let data = try #require(StableDiffusionGenerator.jpegData(from: image))

        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width == 64)
    }

    @Test func eachDrawableStyleHasItsOwnPrompt() {
        let prompts = Set(GeneratedImageStyle.drawableStyles.map { StableDiffusionSettings.defaults(for: $0).prompt })

        #expect(prompts.count == GeneratedImageStyle.drawableStyles.count)
    }

    @Test func generatorGivesALongTimeoutForTheFirstModelLoad() {
        #expect(StableDiffusionGenerator().timeout > GeneratedImagePreparer.generationTimeout)
        #expect(FakeImageGenerator().timeout == GeneratedImagePreparer.generationTimeout)
    }

    @Test func modelHasAllFilesOfTheHuggingFaceFolder() {
        let files = StableDiffusionModel.appleFiles(
            for: ["SafetyChecker", "TextEncoder", "Unet", "VAEDecoder", "VAEEncoder"]
        )

        #expect(files.count == 27)
        #expect(Set(files.map(\.path)).count == 27)
        #expect(files.map(\.size).reduce(0, +) == 1_565_708_085)
    }
}
