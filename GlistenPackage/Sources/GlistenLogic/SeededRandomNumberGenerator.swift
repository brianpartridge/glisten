//
//  SeededRandomNumberGenerator.swift
//  GlistenLogic
//

import Foundation

/// A deterministic random number generator. One seed always gives the same sequence.
///
/// The algorithm is SplitMix64 (Steele, Lea, and Flood, 2014). It is small and fast, and its
/// output is fixed, so a layout built from a seed is the same on every device and every Swift version.
/// Do not use it for security.
public struct SeededRandomNumberGenerator: RandomNumberGenerator, Hashable, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A value in `0 ..< 1` with 53 random bits.
    ///
    /// Use this instead of `Double.random(in:using:)`. The standard library does not promise
    /// that its algorithm stays the same, so it could change a seeded layout.
    public mutating func nextUnitInterval() -> Double {
        Double(next() >> 11) * 0x1.0p-53
    }

    /// A value in `range`. See `nextUnitInterval()`.
    public mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + nextUnitInterval() * (range.upperBound - range.lowerBound)
    }

    /// An index in `0 ..< upperBound`. `upperBound` must be greater than 0.
    ///
    /// The modulo bias is less than `upperBound / 2^64`, which is too small to matter for a layout.
    public mutating func nextIndex(below upperBound: Int) -> Int {
        precondition(upperBound > 0, "upperBound must be greater than 0")
        return Int(next() % UInt64(upperBound))
    }
}
