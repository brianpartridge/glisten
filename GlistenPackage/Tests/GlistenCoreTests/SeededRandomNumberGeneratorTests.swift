//
//  SeededRandomNumberGeneratorTests.swift
//  GlistenCoreTests
//

import Testing
@testable import GlistenCore

struct SeededRandomNumberGeneratorTests {
    private func sequence(seed: UInt64, count: Int = 8) -> [UInt64] {
        var generator = GlistenCore.SeededRandomNumberGenerator(seed: seed)
        return (0 ..< count).map { _ in generator.next() }
    }

    @Test func matchesTheSplitMix64ReferenceOutput() {
        #expect(sequence(seed: 0, count: 3) == [0xE220_A839_7B1D_CDAF, 0x6E78_9E6A_A1B9_65F4, 0x06C4_5D18_8009_454F])
        #expect(sequence(seed: 42, count: 2) == [0xBDD7_3226_2FEB_6E95, 0x28EF_E333_B266_F103])
    }

    @Test func oneSeedGivesOneSequence() {
        #expect(sequence(seed: 1234) == sequence(seed: 1234))
    }

    @Test func twoSeedsGiveDifferentSequences() {
        #expect(sequence(seed: 1) != sequence(seed: 2))
    }

    @Test func unitIntervalStaysInRange() {
        var generator = GlistenCore.SeededRandomNumberGenerator(seed: 7)
        for _ in 0 ..< 10_000 {
            let value = generator.nextUnitInterval()
            #expect(value >= 0 && value < 1)
        }
    }

    @Test func closedRangeStaysInRange() {
        var generator = GlistenCore.SeededRandomNumberGenerator(seed: 7)
        for _ in 0 ..< 10_000 {
            let value = generator.next(in: -15 ... 15)
            #expect(value >= -15 && value <= 15)
        }
    }

    @Test func indexStaysBelowTheBound() {
        var generator = GlistenCore.SeededRandomNumberGenerator(seed: 7)
        var seen = Set<Int>()
        for _ in 0 ..< 1_000 {
            let index = generator.nextIndex(below: 5)
            #expect((0 ..< 5).contains(index))
            seen.insert(index)
        }
        #expect(seen == Set(0 ..< 5))
    }

    @Test func worksWithStandardLibraryAPIs() {
        var first = GlistenCore.SeededRandomNumberGenerator(seed: 99)
        var second = GlistenCore.SeededRandomNumberGenerator(seed: 99)
        #expect(UInt64.random(in: .min ... .max, using: &first) == UInt64.random(in: .min ... .max, using: &second))
    }
}
