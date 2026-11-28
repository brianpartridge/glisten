//
//  CoreImageFilterGeneratorTests.swift
//  GlistenTests
//

import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
@testable import GlistenCore

@MainActor
struct CoreImageFilterGeneratorTests {
    /// A 120 x 80 JPEG with two colors, made in memory.
    private func seedImage() throws -> Data {
        let left = CIImage(color: CIColor(red: 0.9, green: 0.3, blue: 0.2))
            .cropped(to: CGRect(x: 0, y: 0, width: 60, height: 80))
        let right = CIImage(color: CIColor(red: 0.2, green: 0.5, blue: 0.9))
            .cropped(to: CGRect(x: 60, y: 0, width: 60, height: 80))
        let image = left.composited(over: right)
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(CIContext().jpegRepresentation(of: image, colorSpace: colorSpace))
    }

    private func pixelSize(of data: Data) throws -> CGSize {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return CGSize(width: image.width, height: image.height)
    }

    @Test(arguments: GeneratedImageStyle.allCases)
    func eachStyleMakesAnImageOfTheSeedSize(style: GeneratedImageStyle) async throws {
        let seed = try seedImage()

        let output = try await CoreImageFilterGenerator().generateImage(from: seed, style: style)

        #expect(try pixelSize(of: output) == CGSize(width: 120, height: 80))
        #expect(output != seed)
    }

    @Test func stylesLookDifferent() async throws {
        let seed = try seedImage()
        let generator = CoreImageFilterGenerator()

        let cartoon = try await generator.generateImage(from: seed, style: .animation)
        let comic = try await generator.generateImage(from: seed, style: .illustration)
        let sketch = try await generator.generateImage(from: seed, style: .sketch)

        #expect(Set([cartoon, comic, sketch]).count == 3)
    }

    @Test(arguments: PhotoFilter.allCases)
    func eachCatalogFilterKeepsTheImageSize(filter: PhotoFilter) throws {
        let seed = try seedImage()

        let output = try filter.render(seed)

        #expect(try pixelSize(of: output) == CGSize(width: 120, height: 80))
    }

    @Test func stylesUseTheirFilters() {
        #expect(CoreImageFilterGenerator.filter(for: .animation) == .cartoon)
        #expect(CoreImageFilterGenerator.filter(for: .illustration) == .comic)
        #expect(CoreImageFilterGenerator.filter(for: .sketch) == .sketch)
    }

    @Test func dataThatIsNotAnImageThrows() async {
        await #expect(throws: ImageGenerationError.invalidSeedImage) {
            try await CoreImageFilterGenerator().generateImage(from: Data("not an image".utf8), style: .sketch)
        }
    }
}
