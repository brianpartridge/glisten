//
//  CoreImageFilterGenerator.swift
//  Glisten
//

import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Makes a generated image from a seed photo with built-in Core Image filters. It needs no
/// model and no download, and it works on each iPhone that runs the app. The picture keeps
/// the layout of the photo and changes its look.
///
/// The filters run off the main actor. `delay` waits before the work, so the debug menu can
/// show a slow generation.
@MainActor
public final class CoreImageFilterGenerator: ImageGenerator {
    private let delay: Duration

    public var name: String { "Core Image" }

    public init(delay: Duration = .zero) {
        self.delay = delay
    }

    public func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data {
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        return try await Task.detached(priority: .utility) {
            try Self.render(seedImageData, style: style)
        }.value
    }

    /// The filtered image as JPEG data, at the size of the seed.
    nonisolated static func render(_ seedImageData: Data, style: GeneratedImageStyle) throws -> Data {
        guard let input = CIImage(data: seedImageData, options: [.applyOrientationProperty: true]) else {
            throw ImageGenerationError.invalidSeedImage
        }
        let output = filtered(input, style: style).cropped(to: input.extent)
        guard
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let data = CIContext().jpegRepresentation(
                of: output,
                colorSpace: colorSpace,
                options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.85]
            )
        else { throw ImageGenerationError.noImage }
        return data
    }

    private nonisolated static func filtered(_ input: CIImage, style: GeneratedImageStyle) -> CIImage {
        switch style {
        case .animation, .mix: cartoon(input)
        case .illustration: comic(input)
        case .sketch: sketch(input)
        }
    }

    /// Smooth, bright areas of flat color with dark outlines.
    private nonisolated static func cartoon(_ input: CIImage) -> CIImage {
        let smooth = CIFilter.median()
        smooth.inputImage = input.clampedToExtent()
        let vivid = CIFilter.colorControls()
        vivid.inputImage = smooth.outputImage
        vivid.saturation = 1.4
        vivid.contrast = 1.1
        let flat = CIFilter.colorPosterize()
        flat.inputImage = vivid.outputImage
        flat.levels = 7
        let poster = flat.outputImage ?? input
        return outlines(of: input).composited(over: poster)
    }

    /// A comic book look, with halftone dots and heavy outlines.
    private nonisolated static func comic(_ input: CIImage) -> CIImage {
        let filter = CIFilter.comicEffect()
        filter.inputImage = input
        return filter.outputImage ?? input
    }

    /// Pencil lines on light gray shading.
    private nonisolated static func sketch(_ input: CIImage) -> CIImage {
        let gray = CIFilter.photoEffectNoir()
        gray.inputImage = input
        let light = CIFilter.exposureAdjust()
        light.inputImage = gray.outputImage
        light.ev = 1.6
        let paper = (light.outputImage ?? input).composited(over: CIImage(color: .white).cropped(to: input.extent))
        return outlines(of: input).composited(over: paper)
    }

    /// Dark outlines on a clear background.
    private nonisolated static func outlines(of input: CIImage) -> CIImage {
        let lines = CIFilter.lineOverlay()
        lines.inputImage = input
        lines.edgeIntensity = 1.2
        lines.threshold = 0.15
        return lines.outputImage ?? CIImage.empty()
    }
}
