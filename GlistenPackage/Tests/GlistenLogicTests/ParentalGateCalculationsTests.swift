//
//  ParentalGateCalculationsTests.swift
//  GlistenTests
//

import Testing
import Foundation
@testable import GlistenLogic

@MainActor
struct ParentalGateCalculationsTests {

    @Test func generateChallengeProducesValidQuestion() {
        let challenge = ParentalGateCalculations.generateChallenge()
        #expect(challenge.question.contains("÷"))
        #expect(challenge.answer >= 4)
        #expect(challenge.answer <= 12)
    }

    @Test func generateChallengeExcludesFiveAndTenFactors() throws {
        var rng = SeededRandomNumberGenerator(seed: 42)
        var answers: Set<Int> = []
        var divisors: Set<Int> = []

        for _ in 0..<200 {
            let challenge = ParentalGateCalculations.generateChallenge(using: &rng)
            let values = challenge.question
                .components(separatedBy: " ÷ ")
                .compactMap(Int.init)

            try #require(values.count == 2)
            let dividend = values[0]
            let divisor = values[1]

            #expect(divisor != 5)
            #expect(divisor != 10)
            #expect(challenge.answer != 5)
            #expect(challenge.answer != 10)
            #expect(dividend == challenge.answer * divisor)
            answers.insert(challenge.answer)
            divisors.insert(divisor)
        }

        // 200 seeded draws reach every allowed factor, so the exclusions above are not vacuous.
        let allowedFactors: Set = [4, 6, 7, 8, 9, 11, 12]
        #expect(answers == allowedFactors)
        #expect(divisors == allowedFactors)
    }

    @Test func generateChallengeWithSeededRNG() {
        var rng = SeededRandomNumberGenerator(seed: 42)
        let c1 = ParentalGateCalculations.generateChallenge(using: &rng)
        var rng2 = SeededRandomNumberGenerator(seed: 42)
        let c2 = ParentalGateCalculations.generateChallenge(using: &rng2)
        #expect(c1 == c2)

        var rng3 = SeededRandomNumberGenerator(seed: 43)
        let others = (0..<10).map { _ in ParentalGateCalculations.generateChallenge(using: &rng3) }
        #expect(others.contains { $0 != c1 })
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
