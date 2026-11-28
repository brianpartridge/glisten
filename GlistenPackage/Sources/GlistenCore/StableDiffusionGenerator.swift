//
//  StableDiffusionGenerator.swift
//  Glisten
//

import CoreGraphics
import CoreML
import Foundation
import ImageIO
@preconcurrency import StableDiffusion
import Synchronization
import UniformTypeIdentifiers

/// An `ImageGenerator` that runs Stable Diffusion 1.5 on the device, from the seed photo.
///
/// It uses image-to-image: the seed photo is the start, and `strength` controls how far the
/// result moves from it. The model must be in `StableDiffusionModel.folder`. The debug menu
/// downloads it. Each generation loads the model and unloads it at the end, so the app uses
/// the memory only while it generates. The safety checker blocks unsafe results.
@MainActor
public final class StableDiffusionGenerator: ImageGenerator {
    /// The side of the square image that the model uses.
    nonisolated static let imageSide = 512
    /// How far the result moves from the seed photo, from 0 to 1.
    nonisolated static let strength: Float = 0.6
    /// The steps for a strength of 1. The pipeline runs `stepCount * strength` steps.
    nonisolated static let stepCount = 25

    public var name: String { "Stable Diffusion" }
    /// The first load compiles the model for the Neural Engine. That can take minutes.
    public var timeout: Duration { .seconds(600) }
    public private(set) var lastDetail: String?

    private let modelFolder: URL

    public init(modelFolder: URL = StableDiffusionModel.folder) {
        self.modelFolder = modelFolder
    }

    public func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data {
        lastDetail = nil
        guard StableDiffusionModel.isInstalled else {
            throw ImageGenerationError.failed(
                "The Stable Diffusion model is not downloaded. Download it in the debug menu."
            )
        }
        let folder = modelFolder
        let cancelled = CancellationFlag()
        let output = try await withTaskCancellationHandler {
            try await Task.detached(priority: .utility) {
                try Self.run(seed: seedImageData, style: style, folder: folder, cancelled: cancelled)
            }.value
        } onCancel: {
            cancelled.set()
        }
        lastDetail = output.detail
        return output.imageData
    }

    // MARK: - Prompts

    nonisolated static func prompt(for style: GeneratedImageStyle) -> String {
        switch style {
        case .animation, .mix:
            "a colorful 3d animated movie scene, cute cartoon characters, bright flat colors, "
                + "soft lighting, cheerful, for children"
        case .illustration:
            "a comic book illustration, bold black ink outlines, halftone shading, vibrant colors"
        case .sketch:
            "a pencil sketch drawing, graphite shading, hand drawn, on white paper"
        }
    }

    nonisolated static let negativePrompt =
        "photo, photorealistic, blurry, low quality, scary, dark, text, watermark, deformed, ugly"

    // MARK: - Generation

    private struct Output: Sendable {
        var imageData: Data
        var detail: String
    }

    private nonisolated static func run(
        seed: Data,
        style: GeneratedImageStyle,
        folder: URL,
        cancelled: CancellationFlag
    ) throws -> Output {
        let clock = ContinuousClock()
        let start = clock.now
        guard let startingImage = squareImage(from: seed, side: imageSide) else {
            throw ImageGenerationError.invalidSeedImage
        }

        let modelConfiguration = MLModelConfiguration()
        modelConfiguration.computeUnits = .cpuAndNeuralEngine
        let pipeline = try StableDiffusionPipeline(
            resourcesAt: folder,
            controlNet: [],
            configuration: modelConfiguration,
            disableSafety: false,
            reduceMemory: true
        )
        try pipeline.loadResources()
        defer { pipeline.unloadResources() }
        let loaded = clock.now
        try checkCancellation(cancelled)

        var configuration = PipelineConfiguration(prompt: prompt(for: style))
        configuration.negativePrompt = negativePrompt
        configuration.startingImage = startingImage
        configuration.strength = strength
        configuration.stepCount = stepCount
        configuration.seed = UInt32.random(in: 0...UInt32.max)
        configuration.guidanceScale = 7.5
        configuration.schedulerType = .dpmSolverMultistepScheduler

        var steps = 0
        var peakMemory = MemoryFootprint.current
        let images = try pipeline.generateImages(configuration: configuration) { progress in
            steps = progress.stepCount
            peakMemory = max(peakMemory, MemoryFootprint.current)
            return !cancelled.isSet
        }
        try checkCancellation(cancelled)
        let generated = clock.now

        guard let result = images.first else { throw ImageGenerationError.noImage }
        guard let image = result else {
            throw ImageGenerationError.failed("The safety checker blocked the image.")
        }
        guard let data = jpegData(from: image) else { throw ImageGenerationError.noImage }

        let detail = "load \(seconds(loaded - start)), \(steps) steps in \(seconds(generated - loaded)), "
            + "peak memory \(StableDiffusionModel.sizeText(Int64(peakMemory)))"
        return Output(imageData: data, detail: detail)
    }

    private nonisolated static func checkCancellation(_ cancelled: CancellationFlag) throws {
        if cancelled.isSet { throw CancellationError() }
    }

    private nonisolated static func seconds(_ duration: Duration) -> String {
        let value = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return String(format: "%.1f s", value)
    }

    // MARK: - Images

    /// The center square of the image, scaled to `side` × `side`, in sRGB.
    nonisolated static func squareImage(from data: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let crop = min(image.width, image.height)
        let rect = CGRect(x: (image.width - crop) / 2, y: (image.height - crop) / 2, width: crop, height: crop)
        guard let square = image.cropping(to: rect),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    nonisolated static func jpegData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// A flag that the cancellation handler sets and the generation reads on another thread.
private final class CancellationFlag: Sendable {
    private let value = Atomic<Bool>(false)
    var isSet: Bool { value.load(ordering: .relaxed) }
    func set() { value.store(true, ordering: .relaxed) }
}

/// The memory that the app uses now, in bytes.
enum MemoryFootprint {
    nonisolated static var current: UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
