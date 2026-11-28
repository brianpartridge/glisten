//
//  PhotoDescriber.swift
//  Glisten
//

import CoreGraphics
import Foundation
import FoundationModels

/// Describes a photo in a short phrase with Apple's on-device Foundation Models, for the
/// Stable Diffusion prompt. The photo does not leave the device.
public enum PhotoDescriber {
    /// The most words of a description. The prompt of the model has a limit of 77 tokens,
    /// and the style words need some of them.
    static let maximumWords = 20

    static let instructions = """
        You describe photos for an image generator. Reply with one short phrase of at most \
        15 words. Name only the main subjects, what they do, and the place. \
        Do not name people or guess ages. Do not describe the style, the colors, or the photo quality.
        """

    /// A short phrase that describes the photo. Throws `ImageGenerationError.unavailable`
    /// when the device has no Foundation Models with image input.
    public static func describe(_ image: CGImage) async throws -> String {
        guard #available(iOS 27.0, macOS 27.0, *) else { throw ImageGenerationError.unavailable }
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.capabilities.contains(.vision) else {
            throw ImageGenerationError.unavailable
        }
        let session = LanguageModelSession(model: model, instructions: instructions)
        let response = try await session.respond {
            "Describe this photo."
            Attachment(image)
        }
        let description = cleaned(response.content)
        guard !description.isEmpty else { throw ImageGenerationError.noImage }
        return description
    }

    /// One line, without the end punctuation and quotation marks, at most `maximumWords` words.
    nonisolated static func cleaned(_ text: String) -> String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = CharacterSet.whitespaces.union(.punctuationCharacters).union(CharacterSet(charactersIn: "\"“”"))
        let words = firstLine
            .trimmingCharacters(in: trimmed)
            .split(separator: " ")
            .prefix(maximumWords)
        return words.joined(separator: " ")
    }
}
