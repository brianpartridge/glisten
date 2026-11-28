//
//  StableDiffusionSettings.swift
//  Glisten
//

import Dependencies
import Foundation

/// The values that control one Stable Diffusion generation.
public struct StableDiffusionSettings: Codable, Equatable, Sendable {
    public var prompt: String
    public var negativePrompt: String
    /// How far the result moves from the seed photo, from 0 to 1. A low value keeps more of
    /// the photo.
    public var strength: Float
    /// How strongly the result follows the prompt.
    public var guidanceScale: Float
    /// The steps for a strength of 1. The pipeline runs about `stepCount * strength` steps.
    public var stepCount: Int
    /// The random seed. Nil gives a new random seed for each generation.
    public var seed: UInt32?
    /// When true, Foundation Models describes the seed photo, and the description goes in
    /// front of `prompt`.
    public var describesPhoto: Bool

    public init(
        prompt: String,
        negativePrompt: String = Self.defaultNegativePrompt,
        strength: Float = 0.5,
        guidanceScale: Float = 6.5,
        stepCount: Int = 30,
        seed: UInt32? = nil,
        describesPhoto: Bool = true
    ) {
        self.prompt = prompt
        self.negativePrompt = negativePrompt
        self.strength = strength
        self.guidanceScale = guidanceScale
        self.stepCount = stepCount
        self.seed = seed
        self.describesPhoto = describesPhoto
    }

    /// Settings that an older build saved have no `describesPhoto`. They get `true`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        prompt = try container.decode(String.self, forKey: .prompt)
        negativePrompt = try container.decode(String.self, forKey: .negativePrompt)
        strength = try container.decode(Float.self, forKey: .strength)
        guidanceScale = try container.decode(Float.self, forKey: .guidanceScale)
        stepCount = try container.decode(Int.self, forKey: .stepCount)
        seed = try container.decodeIfPresent(UInt32.self, forKey: .seed)
        describesPhoto = try container.decodeIfPresent(Bool.self, forKey: .describesPhoto) ?? true
    }

    /// The prompt for the model: the photo description, if there is one, then the style words.
    public func fullPrompt(description: String?) -> String {
        guard let description, !description.isEmpty else { return prompt }
        return prompt.isEmpty ? description : "\(description), \(prompt)"
    }

    /// The steps that the pipeline runs.
    public var effectiveStepCount: Int { max(1, Int(Float(stepCount) * strength)) }

    public static let defaultNegativePrompt = "photo, photorealistic, blurry, low quality, scary, dark, text, "
        + "watermark, deformed, distorted face, disfigured, mutated, extra fingers, extra limbs, ugly"

    /// The settings in the code for the style. The prompts have only style words, so the
    /// model does not add new objects to the photo.
    public static func defaults(for style: GeneratedImageStyle) -> StableDiffusionSettings {
        switch style {
        case .animation, .mix:
            StableDiffusionSettings(prompt: "cartoon style, bright flat colors, clean outlines, soft lighting")
        case .illustration:
            StableDiffusionSettings(
                prompt: "comic book style, bold black ink outlines, halftone shading, vibrant colors"
            )
        case .sketch:
            StableDiffusionSettings(prompt: "pencil sketch, graphite shading, hand drawn lines, white paper")
        }
    }
}

/// The settings that the debug tuning screen saves for each style. Brushes use them in place
/// of `StableDiffusionSettings.defaults(for:)`. Kept across launches in `keyValueStore`.
public struct StableDiffusionSettingsOverride: Sendable {
    @Dependency(\.keyValueStore) private var keyValueStore

    public init() {}

    static func key(for style: GeneratedImageStyle) -> String {
        "debug.stableDiffusionSettings.\(style.rawValue)"
    }

    /// The saved settings of the style, or nil.
    public func value(for style: GeneratedImageStyle) -> StableDiffusionSettings? {
        keyValueStore.data(forKey: Self.key(for: style))
            .flatMap { try? JSONDecoder().decode(StableDiffusionSettings.self, from: $0) }
    }

    /// The saved settings of the style, or the defaults.
    public func settings(for style: GeneratedImageStyle) -> StableDiffusionSettings {
        value(for: style) ?? .defaults(for: style)
    }

    /// Saves the settings. Nil removes them, so the style uses the defaults again.
    public func setValue(_ settings: StableDiffusionSettings?, for style: GeneratedImageStyle) {
        if let settings, let data = try? JSONEncoder().encode(settings) {
            keyValueStore.set(data, forKey: Self.key(for: style))
        } else {
            keyValueStore.removeValue(forKey: Self.key(for: style))
        }
    }
}
