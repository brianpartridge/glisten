//
//  FakeFilterImageGenerator.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import CoreImage
import CoreImage.CIFilterBuiltins
import GlistenCore
import UIKit

/// A debug image generator for devices that cannot generate images. After `delay`, it
/// returns the seed photo with a filter for each style, so the result looks generated.
@MainActor
final class FakeFilterImageGenerator: ImageGenerator {
    private let delay: Duration

    init(delay: Duration = .seconds(3)) {
        self.delay = delay
    }

    func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data {
        try await Task.sleep(for: delay)
        guard let input = CIImage(data: seedImageData) else {
            throw ImageGenerationError.invalidSeedImage
        }
        guard
            let output = Self.filtered(input, style: style),
            let cgImage = CIContext().createCGImage(output, from: input.extent),
            let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8)
        else { throw ImageGenerationError.noImage }
        return data
    }

    private static func filtered(_ input: CIImage, style: GeneratedImageStyle) -> CIImage? {
        switch style {
        case .animation, .mix:
            let filter = CIFilter.colorPosterize()
            filter.inputImage = input
            filter.levels = 6
            return filter.outputImage
        case .illustration:
            let filter = CIFilter.comicEffect()
            filter.inputImage = input
            return filter.outputImage
        case .sketch:
            let filter = CIFilter.lineOverlay()
            filter.inputImage = input
            return filter.outputImage?.composited(over: CIImage(color: .white).cropped(to: input.extent))
        }
    }
}
#endif
