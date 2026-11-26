//
//  ImageGenerator.swift
//  Glisten
//

import GlistenCore
import ImagePlayground
import UIKit

/// Generates an image from a seed photo with Apple's on-device image generation.
/// The device must support Apple Intelligence, and the user must turn it on.
///
/// On iOS 27 and later, it asks for the supported size nearest to `targetPixelSize`, for
/// example the screen. Earlier versions choose their own size.
@MainActor
final class RealImageGenerator: ImageGenerator {
    private let targetPixelSize: CGSize?

    init(targetPixelSize: CGSize?) {
        self.targetPixelSize = targetPixelSize
    }

    /// The styles to try when the device does not offer the requested style, in order.
    private static let fallbackStyles: [ImagePlaygroundStyle] = [.animation, .illustration, .sketch]

    func generateImage(from seedImageData: Data, style: GeneratedImageStyle) async throws -> Data {
        guard let seed = UIImage(data: seedImageData)?.cgImage else {
            throw ImageGenerationError.invalidSeedImage
        }
        let creator: ImageCreator
        do {
            creator = try await ImageCreator()
        } catch {
            throw ImageGenerationError.failed("ImageCreator did not start: \(error) (\(error.localizedDescription))")
        }
        let requested = Self.playgroundStyle(for: style)
        let candidates = [requested] + Self.fallbackStyles
        guard let playgroundStyle = candidates.first(where: creator.availableStyles.contains) else {
            let available = creator.availableStyles.map(\.id).joined(separator: ", ")
            throw ImageGenerationError.failed("No supported style. The device offers: \(available).")
        }
        let concepts: [ImagePlaygroundConcept] = [.image(seed)]
        let image: CGImage?
        if #available(iOS 27.0, *), let targetPixelSize {
            var options = ImagePlaygroundOptions()
            options.sizeSpecification = .closest(to: targetPixelSize)
            image = try await Self.firstImage(
                of: creator.images(for: concepts, style: playgroundStyle, options: options, limit: 1)
            )
        } else {
            image = try await Self.firstImage(of: creator.images(for: concepts, style: playgroundStyle, limit: 1))
        }
        guard let image, let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.8) else {
            throw ImageGenerationError.noImage
        }
        return data
    }

    private static func firstImage(
        of images: some AsyncSequence<ImageCreator.CreatedImage, any Error>
    ) async throws -> CGImage? {
        for try await image in images {
            return image.cgImage
        }
        return nil
    }

    private static func playgroundStyle(for style: GeneratedImageStyle) -> ImagePlaygroundStyle {
        switch style {
        case .animation, .mix: .animation
        case .illustration: .illustration
        case .sketch: .sketch
        }
    }
}
