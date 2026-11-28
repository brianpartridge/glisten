//
//  ImageGenerator.swift
//  Glisten
//

import Foundation

/// Makes a new image from a seed image. This is the one point where an image engine plugs in.
///
/// The app uses only this protocol. `GeneratedImagePreparer` calls it, and
/// `BrushingActivityServices.makeImageGenerator` picks the implementation:
/// - `CoreImageFilterGenerator`: built-in Core Image filters. It is the live engine.
/// - `StableDiffusionGenerator`: Stable Diffusion on the device. The debug menu selects it.
/// - `FakeImageGenerator`: tests, and the Fail and Hang modes of the debug menu.
///
/// To add an engine, add a type that conforms to this protocol, and return it from
/// `makeImageGenerator` in `BrushingActivityServices.live`. Nothing else changes.
@MainActor
public protocol ImageGenerator: Sendable {
    /// A short name for the log, for example "Core Image".
    var name: String { get }

    /// Returns the bytes of a new image that looks like the seed image, in `style`.
    /// `style` is never `.mix`. Throws when the generation fails.
    func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data

    /// The longest time that one generation can take. A longer generation is cancelled.
    var timeout: Duration { get }

    /// More text for the log about the last generation, for example the times of its steps.
    var lastDetail: String? { get }
}

public extension ImageGenerator {
    var timeout: Duration { GeneratedImagePreparer.generationTimeout }
    var lastDetail: String? { nil }
}

public enum ImageGenerationError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The device or the settings do not allow image generation.
    case unavailable
    /// The seed image cannot be read.
    case invalidSeedImage
    /// The generator returned no image.
    case noImage
    /// The generator failed for the reason in the text.
    case failed(String)

    public var description: String {
        switch self {
        case .unavailable: "Image generation is not available on this device."
        case .invalidSeedImage: "The seed photo cannot be read."
        case .noImage: "The generator returned no image."
        case .failed(let reason): reason
        }
    }
}

/// An `ImageGenerator` for tests and previews. It records each seed image in `seedImages` and
/// each style in `styles`, and returns `result`. When `waitsForCancellation` is true, it
/// returns only when its task is cancelled.
@MainActor
public final class FakeImageGenerator: ImageGenerator {
    public var result: Result<Data, ImageGenerationError>
    public var waitsForCancellation: Bool
    public private(set) var seedImages: [Data] = []
    public private(set) var styles: [GeneratedImageStyle] = []

    public var name: String { "Fake" }

    public init(
        result: Result<Data, ImageGenerationError> = .failure(.unavailable),
        waitsForCancellation: Bool = false
    ) {
        self.result = result
        self.waitsForCancellation = waitsForCancellation
    }

    public func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data {
        seedImages.append(seedImageData)
        styles.append(style)
        if waitsForCancellation {
            // The stream never yields. Its loop ends only when the task is cancelled.
            let (stream, continuation) = AsyncStream<Void>.makeStream()
            for await _ in stream {}
            withExtendedLifetime(continuation) {}
            throw CancellationError()
        }
        return try result.get()
    }
}
