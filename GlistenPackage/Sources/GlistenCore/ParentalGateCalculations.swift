//
//  ParentalGateCalculations.swift
//  Glisten
//

import Foundation

public enum ParentalGateCalculations {
    private static let allowedFactors = [4, 6, 7, 8, 9, 11, 12]

    public struct Challenge: Equatable, Sendable {
        public let question: String
        public let answer: Int

        public init(question: String, answer: Int) {
            self.question = question
            self.answer = answer
        }
    }

    /// Generates a random division challenge suitable as a parental gate.
    /// Uses selected factors in the range 4...12 while avoiding common skip-counting values.
    /// The dividend is built from two whole numbers so the answer is always an integer.
    public static func generateChallenge(using generator: inout some RandomNumberGenerator) -> Challenge {
        let answer = allowedFactors.randomElement(using: &generator) ?? 4
        let divisor = allowedFactors.randomElement(using: &generator) ?? 4
        let dividend = answer * divisor
        return Challenge(question: "\(dividend) ÷ \(divisor)", answer: answer)
    }

    /// Generates a challenge using the system random number generator.
    public static func generateChallenge() -> Challenge {
        var rng = SystemRandomNumberGenerator()
        return generateChallenge(using: &rng)
    }

    /// Returns true if the user's text input matches the expected answer.
    public static func validate(input: String, challenge: Challenge) -> Bool {
        guard let value = Int(input.trimmingCharacters(in: .whitespaces)) else {
            return false
        }
        return value == challenge.answer
    }
}
