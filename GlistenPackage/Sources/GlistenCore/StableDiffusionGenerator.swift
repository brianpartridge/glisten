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
/// It uses image-to-image: the seed photo is the start, and the `StableDiffusionSettings` of
/// the style control the prompt and how far the result moves from it. It uses the model that
/// `StableDiffusionModelSelection` stores, which must be downloaded. The debug menu
/// downloads it. Each generation loads the model and unloads it at the end, so the app uses
/// the memory only while it generates. The safety checker blocks unsafe results.
@MainActor
public final class StableDiffusionGenerator: ImageGenerator {
    /// The result of one generation.
    public struct Output: Sendable {
        public var imageData: Data
        /// The random seed that the generation used.
        public var seed: UInt32
        /// The description of the photo from Foundation Models, or nil.
        public var photoDescription: String?
        /// The prompt that the model got.
        public var prompt: String
        /// The load time, the step time, and the peak memory, for the log.
        public var detail: String
    }

    /// The side of the square image that the model uses.
    nonisolated static let imageSide = 512

    public var name: String { "Stable Diffusion" }
    /// The first load compiles the model for the Neural Engine. That can take minutes.
    public var timeout: Duration { .seconds(600) }
    public private(set) var lastDetail: String?

    private let model: @MainActor () -> StableDiffusionModel
    private let settings: @MainActor (GeneratedImageStyle) -> StableDiffusionSettings
    private let describePhoto: @Sendable (CGImage) async throws -> String

    /// `settings` gives the settings for a style. By default, the settings that the debug
    /// tuning screen saved, or the defaults in the code.
    public init(
        model: @escaping @MainActor () -> StableDiffusionModel = { StableDiffusionModelSelection().value },
        settings: @escaping @MainActor (GeneratedImageStyle) -> StableDiffusionSettings = {
            StableDiffusionSettingsOverride().settings(for: $0)
        },
        describePhoto: @escaping @Sendable (CGImage) async throws -> String = PhotoDescriber.describe
    ) {
        self.model = model
        self.settings = settings
        self.describePhoto = describePhoto
    }

    public func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data {
        lastDetail = nil
        let output = try await generate(from: seedImageData, settings: settings(style))
        lastDetail = output.detail
        return output.imageData
    }

    /// Generates one image with the settings. The debug tuning screen calls this directly.
    public func generate(from seedImageData: Data, settings: StableDiffusionSettings) async throws -> Output {
        let model = model()
        guard model.isInstalled else {
            throw ImageGenerationError.failed(
                "The \(model.title) model is not downloaded. Download it in the debug menu."
            )
        }
        guard let startingImage = Self.squareImage(from: seedImageData, side: Self.imageSide) else {
            throw ImageGenerationError.invalidSeedImage
        }
        let description = try await describe(startingImage, if: settings.describesPhoto)
        let prompt = settings.fullPrompt(description: description.text)
        let folder = model.folder
        let cancelled = CancellationFlag()
        var output = try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                try Self.run(
                    startingImage: startingImage, prompt: prompt, settings: settings,
                    folder: folder, cancelled: cancelled
                )
            }.value
        } onCancel: {
            cancelled.set()
        }
        output.photoDescription = description.text
        output.detail = "\(model.title), \(description.detail), \(output.detail)"
        return output
    }

    /// The description of the photo, and a note for the log. A failed description is not an
    /// error: the generation uses the style words only.
    private func describe(_ image: CGImage, if describes: Bool) async throws -> (text: String?, detail: String) {
        guard describes else { return (nil, "no description") }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let text = try await describePhoto(image)
            return (text, "description in \(Self.seconds(clock.now - start))")
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return (nil, "no description (\(ImageGeneration.describe(error)))")
        }
    }

    // MARK: - Generation

    private nonisolated static func run(
        startingImage: CGImage,
        prompt: String,
        settings: StableDiffusionSettings,
        folder: URL,
        cancelled: CancellationFlag
    ) throws -> Output {
        let clock = ContinuousClock()
        let start = clock.now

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

        var configuration = PipelineConfiguration(prompt: prompt)
        configuration.negativePrompt = settings.negativePrompt
        configuration.startingImage = startingImage
        configuration.strength = settings.strength
        configuration.stepCount = settings.stepCount
        configuration.seed = settings.seed ?? UInt32.random(in: 0...UInt32.max)
        configuration.guidanceScale = settings.guidanceScale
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

        let detail = "seed \(configuration.seed), load \(seconds(loaded - start)), "
            + "\(steps) steps in \(seconds(generated - loaded)), "
            + "peak memory \(StableDiffusionModel.sizeText(Int64(peakMemory)))"
        return Output(
            imageData: data, seed: configuration.seed, photoDescription: nil, prompt: prompt, detail: detail
        )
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
