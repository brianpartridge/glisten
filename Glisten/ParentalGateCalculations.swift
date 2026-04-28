//
//  ParentalGateCalculations.swift
//  Glisten
//

import Foundation

enum ParentalGateCalculations {
    private static let allowedFactors = [4, 6, 7, 8, 9, 11, 12]

    struct Challenge: Equatable, Sendable {
        let question: String
        let answer: Int
    }

    /// Generates a random multiplication challenge suitable as a parental gate.
    /// Uses selected factors in the range 4...12 while avoiding common skip-counting values.
    static func generateChallenge(using generator: inout some RandomNumberGenerator) -> Challenge {
        let a = allowedFactors.randomElement(using: &generator) ?? 4
        let b = allowedFactors.randomElement(using: &generator) ?? 4
        return Challenge(question: "\(a) × \(b)", answer: a * b)
    }

    /// Generates a challenge using the system random number generator.
    static func generateChallenge() -> Challenge {
        var rng = SystemRandomNumberGenerator()
        return generateChallenge(using: &rng)
    }

    /// Returns true if the user's text input matches the expected answer.
    static func validate(input: String, challenge: Challenge) -> Bool {
        guard let value = Int(input.trimmingCharacters(in: .whitespaces)) else {
            return false
        }
        return value == challenge.answer
    }
}
