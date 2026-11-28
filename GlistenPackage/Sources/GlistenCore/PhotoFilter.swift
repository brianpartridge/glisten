//
//  PhotoFilter.swift
//  Glisten
//

import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// The catalog of built-in Core Image filters. `CoreImageFilterGenerator` uses some of them
/// for the generated image styles, and the debug Filter Demo shows all of them, so you can
/// judge each one on real photos. To make a filter a style, map a `GeneratedImageStyle` to
/// it in `CoreImageFilterGenerator.filter(for:)`.
///
/// Each size setting is a fraction of the image size, so a filter looks the same on a small
/// demo photo and on a full seed photo.
public enum PhotoFilter: String, CaseIterable, Sendable, Identifiable {
    case cartoon, comic, sketch
    case pixelArt, crayon, mosaic, popArt, retro
    case twirl, bulge, kaleidoscope, thermal, xRay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cartoon: "Cartoon"
        case .comic: "Comic"
        case .sketch: "Sketch"
        case .pixelArt: "Pixel Art"
        case .crayon: "Crayon"
        case .mosaic: "Mosaic"
        case .popArt: "Pop Art"
        case .retro: "Retro"
        case .twirl: "Twirl"
        case .bulge: "Bulge"
        case .kaleidoscope: "Kaleidoscope"
        case .thermal: "Thermal"
        case .xRay: "X-Ray"
        }
    }

    /// The filtered image as JPEG data, at the size of the input image.
    public nonisolated func render(_ imageData: Data) throws -> Data {
        guard let input = CIImage(data: imageData, options: [.applyOrientationProperty: true]) else {
            throw ImageGenerationError.invalidSeedImage
        }
        let output = apply(to: input).cropped(to: input.extent)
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

    // One case for each filter, so the dispatch is long but simple.
    // swiftlint:disable:next cyclomatic_complexity
    nonisolated func apply(to input: CIImage) -> CIImage {
        switch self {
        case .cartoon: Self.cartoon(input)
        case .comic: Self.comic(input)
        case .sketch: Self.sketch(input)
        case .pixelArt: Self.pixelArt(input)
        case .crayon: Self.crayon(input)
        case .mosaic: Self.mosaic(input)
        case .popArt: Self.popArt(input)
        case .retro: Self.retro(input)
        case .twirl: Self.twirl(input)
        case .bulge: Self.bulge(input)
        case .kaleidoscope: Self.kaleidoscope(input)
        case .thermal: Self.thermal(input)
        case .xRay: Self.xRay(input)
        }
    }

    // MARK: - Filters

    private nonisolated static func pixelArt(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let pixels = CIFilter.pixellate()
        pixels.inputImage = input.clampedToExtent()
        pixels.center = center
        pixels.scale = Float(short / 40)
        return Self.palettize(pixels.outputImage ?? input, colors: 12, in: extent)
    }

    private nonisolated static func crayon(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let smooth = CIFilter.median()
        smooth.inputImage = Self.vivid(input, saturation: 1.5).clampedToExtent()
        return Self.palettize(smooth.outputImage ?? input, colors: 7, in: extent)
    }

    private nonisolated static func mosaic(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let filter = CIFilter.crystallize()
        filter.inputImage = input.clampedToExtent()
        filter.center = center
        filter.radius = Float(short / 30)
        return filter.outputImage ?? input
    }

    private nonisolated static func popArt(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let filter = CIFilter.cmykHalftone()
        filter.inputImage = Self.vivid(input, saturation: 1.6)
        filter.center = center
        filter.width = Float(short / 60)
        filter.sharpness = 0.8
        return filter.outputImage ?? input
    }

    private nonisolated static func retro(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let dither = CIFilter.dither()
        dither.inputImage = input
        dither.intensity = 0.5
        let palette = Self.palette([
            CIColor(red: 0.06, green: 0.22, blue: 0.06),
            CIColor(red: 0.19, green: 0.38, blue: 0.19),
            CIColor(red: 0.55, green: 0.67, blue: 0.06),
            CIColor(red: 0.61, green: 0.74, blue: 0.06)
        ])
        let pixels = CIFilter.pixellate()
        pixels.inputImage = (dither.outputImage ?? input).clampedToExtent()
        pixels.center = center
        pixels.scale = Float(short / 80)
        let mapped = CIFilter.palettize()
        mapped.inputImage = pixels.outputImage
        mapped.paletteImage = palette
        return mapped.outputImage ?? input
    }

    private nonisolated static func twirl(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let filter = CIFilter.twirlDistortion()
        filter.inputImage = input.clampedToExtent()
        filter.center = center
        filter.radius = Float(short * 0.45)
        filter.angle = .pi
        return filter.outputImage ?? input
    }

    private nonisolated static func bulge(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let filter = CIFilter.bumpDistortion()
        filter.inputImage = input.clampedToExtent()
        filter.center = center
        filter.radius = Float(short * 0.5)
        filter.scale = 1
        return filter.outputImage ?? input
    }

    private nonisolated static func kaleidoscope(_ input: CIImage) -> CIImage {
        let extent = input.extent
        let short = min(extent.width, extent.height)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        let filter = CIFilter.triangleKaleidoscope()
        filter.inputImage = input.clampedToExtent()
        filter.point = center
        filter.size = Float(short * 0.35)
        filter.rotation = 0.6
        filter.decay = 0.85
        return filter.outputImage ?? input
    }

    private nonisolated static func thermal(_ input: CIImage) -> CIImage {
        let filter = CIFilter.thermal()
        filter.inputImage = input
        return filter.outputImage ?? input
    }

    private nonisolated static func xRay(_ input: CIImage) -> CIImage {
        let filter = CIFilter.xRay()
        filter.inputImage = input
        return filter.outputImage ?? input
    }

    // MARK: - Pieces

    /// Smooth, bright areas of flat color with dark outlines.
    private nonisolated static func cartoon(_ input: CIImage) -> CIImage {
        let smooth = CIFilter.median()
        smooth.inputImage = input.clampedToExtent()
        let vivid = vivid(smooth.outputImage ?? input, saturation: 1.4)
        let flat = CIFilter.colorPosterize()
        flat.inputImage = vivid
        flat.levels = 7
        return outlines(of: input).composited(over: flat.outputImage ?? input)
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
        lines.nrNoiseLevel = 0.15
        lines.edgeIntensity = 0.8
        lines.threshold = 0.4
        return lines.outputImage ?? CIImage.empty()
    }

    private nonisolated static func vivid(_ input: CIImage, saturation: Float) -> CIImage {
        let filter = CIFilter.colorControls()
        filter.inputImage = input
        filter.saturation = saturation
        filter.contrast = 1.1
        return filter.outputImage ?? input
    }

    /// Maps the image to the main colors of the image itself.
    private nonisolated static func palettize(_ input: CIImage, colors: Int, in extent: CGRect) -> CIImage {
        let means = CIFilter.kMeans()
        means.inputImage = input.cropped(to: extent)
        means.extent = extent
        means.count = colors
        means.passes = 5
        means.perceptual = true
        guard let palette = means.outputImage?.settingAlphaOne(in: CGRect(x: 0, y: 0, width: colors, height: 1)) else {
            return input
        }
        let mapped = CIFilter.palettize()
        mapped.inputImage = input
        mapped.paletteImage = palette
        mapped.perceptual = true
        return mapped.outputImage ?? input
    }

    /// A palette image of 1 pixel for each color.
    private nonisolated static func palette(_ colors: [CIColor]) -> CIImage {
        colors.enumerated().reduce(CIImage.empty()) { image, item in
            CIImage(color: item.element)
                .cropped(to: CGRect(x: item.offset, y: 0, width: 1, height: 1))
                .composited(over: image)
        }
    }
}
