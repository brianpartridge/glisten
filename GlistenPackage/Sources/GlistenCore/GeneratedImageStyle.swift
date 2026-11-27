//
//  GeneratedImageStyle.swift
//  Glisten
//

import Foundation
import StructuredQueries

/// The look of a generated image. Stored in the profiles table, so do not rename raw values.
public enum GeneratedImageStyle: String, Codable, CaseIterable, Sendable, QueryBindable {
    case animation = "Animation"
    case illustration = "Illustration"
    case sketch = "Sketch"
    /// A random one of the other styles for each brush.
    case mix = "Mix"

    /// The styles that the generator can draw. `mix` is not one of them.
    public static let drawableStyles: [GeneratedImageStyle] = [.animation, .illustration, .sketch]

    /// The name that the app shows. The raw values are the names of an earlier design.
    public var title: String {
        switch self {
        case .animation: "Cartoon"
        case .illustration: "Comic"
        case .sketch: "Sketch"
        case .mix: "Mix"
        }
    }

    public var description: String {
        switch self {
        case .animation: return "Bright, flat colors with dark outlines"
        case .illustration: return "A comic book look with halftone dots"
        case .sketch: return "Pencil lines on light gray"
        case .mix: return "A different style for each brush"
        }
    }

    /// The style to draw. For `mix`, a random drawable style. For other styles, the style itself.
    public func resolved(using generator: inout some RandomNumberGenerator) -> GeneratedImageStyle {
        guard self == .mix else { return self }
        let index = Int(generator.next() % UInt64(Self.drawableStyles.count))
        return Self.drawableStyles[index]
    }
}
