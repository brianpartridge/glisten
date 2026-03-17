//
//  ParentalGateCalculations.swift
//  Glisten
//

import Foundation

enum ParentalGateCalculations {
    struct Challenge: Equatable, Sendable {
        let question: String
        let answer: Int
    }

    /// Generates a random multiplication challenge suitable as a parental gate.
    /// Uses factors in the range 4...12 to be easy for adults but hard for young kids.
    static func generateChallenge(using generator: inout some RandomNumberGenerator) -> Challenge {
        let a = Int.random(in: 4...12, using: &generator)
        let b = Int.random(in: 4...12, using: &generator)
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
