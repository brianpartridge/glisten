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
        let filter = Self.filter(for: style)
        return try await Task.detached(priority: .utility) {
            try filter.render(seedImageData)
        }.value
    }

    /// The filter of each style. Change a style's look here. `PhotoFilter` lists the choices.
    public nonisolated static func filter(for style: GeneratedImageStyle) -> PhotoFilter {
        switch style {
        case .animation, .mix: .cartoon
        case .illustration: .comic
        case .sketch: .sketch
        }
    }
}
