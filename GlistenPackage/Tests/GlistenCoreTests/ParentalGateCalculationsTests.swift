//
//  ParentalGateCalculationsTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenCore

@MainActor
struct ParentalGateCalculationsTests {

    @Test func generateChallengeProducesValidQuestion() {
        let challenge = ParentalGateCalculations.generateChallenge()
        #expect(challenge.question.contains("÷"))
        #expect(challenge.answer >= 4)
        #expect(challenge.answer <= 12)
    }

    @Test func generateChallengeExcludesFiveAndTenFactors() {
        var rng = SeededRandomNumberGenerator(seed: 42)

        for _ in 0..<200 {
            let challenge = ParentalGateCalculations.generateChallenge(using: &rng)
            let values = challenge.question
                .components(separatedBy: " ÷ ")
                .compactMap(Int.init)

            #expect(values.count == 2)
            let dividend = values[0]
            let divisor = values[1]

            #expect(divisor != 5)
            #expect(divisor != 10)
            #expect(challenge.answer != 5)
            #expect(challenge.answer != 10)
            #expect(dividend == challenge.answer * divisor)
        }
    }

    @Test func generateChallengeWithSeededRNG() {
        var rng = SeededRandomNumberGenerator(seed: 42)
        let c1 = ParentalGateCalculations.generateChallenge(using: &rng)
        var rng2 = SeededRandomNumberGenerator(seed: 42)
        let c2 = ParentalGateCalculations.generateChallenge(using: &rng2)
        #expect(c1 == c2)
    }

    @Test func validateCorrectAnswer() {
        let challenge = ParentalGateCalculations.Challenge(question: "42 ÷ 7", answer: 6)
        #expect(ParentalGateCalculations.validate(input: "6", challenge: challenge) == true)
    }

    @Test func validateIncorrectAnswer() {
        let challenge = ParentalGateCalculations.Challenge(question: "42 ÷ 7", answer: 6)
        #expect(ParentalGateCalculations.validate(input: "7", challenge: challenge) == false)
    }

    @Test func validateWithWhitespace() {
        let challenge = ParentalGateCalculations.Challenge(question: "42 ÷ 7", answer: 6)
        #expect(ParentalGateCalculations.validate(input: " 6 ", challenge: challenge) == true)
    }

    @Test func validateNonNumericInput() {
        let challenge = ParentalGateCalculations.Challenge(question: "42 ÷ 7", answer: 6)
        #expect(ParentalGateCalculations.validate(input: "abc", challenge: challenge) == false)
    }

    @Test func validateEmptyInput() {
        let challenge = ParentalGateCalculations.Challenge(question: "42 ÷ 7", answer: 6)
        #expect(ParentalGateCalculations.validate(input: "", challenge: challenge) == false)
    }
}

/// A simple seeded RNG for deterministic tests.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        // xorshift64
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
