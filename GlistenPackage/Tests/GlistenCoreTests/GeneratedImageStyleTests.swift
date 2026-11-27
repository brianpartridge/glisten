//
//  GeneratedImageStyleTests.swift
//  GlistenTests
//

import Foundation
import Testing
@testable import GlistenCore

struct GeneratedImageStyleTests {
    @Test func rawValuesAreStable() {
        #expect(GeneratedImageStyle.allCases.map(\.rawValue) == ["Animation", "Illustration", "Sketch", "Mix"])
    }

    @Test func titlesAreTheNewNames() {
        #expect(GeneratedImageStyle.allCases.map(\.title) == ["Cartoon", "Comic", "Sketch", "Mix"])
    }

    @Test(arguments: GeneratedImageStyle.drawableStyles)
    func drawableStyleResolvesToItself(style: GeneratedImageStyle) {
        var generator = SeededRandomNumberGenerator(seed: 0)
        #expect(style.resolved(using: &generator) == style)
    }

    @Test func mixResolvesToEachDrawableStyle() {
        var generator = SeededRandomNumberGenerator(seed: 0)
        let resolved = Set((0..<100).map { _ in GeneratedImageStyle.mix.resolved(using: &generator) })
        #expect(resolved == Set(GeneratedImageStyle.drawableStyles))
    }

    @Test func mixGivesTheSameSequenceForTheSameSeed() {
        var first = SeededRandomNumberGenerator(seed: 7)
        var second = SeededRandomNumberGenerator(seed: 7)
        let firstStyles = (0..<10).map { _ in GeneratedImageStyle.mix.resolved(using: &first) }
        let secondStyles = (0..<10).map { _ in GeneratedImageStyle.mix.resolved(using: &second) }
        #expect(firstStyles == secondStyles)
    }
}
