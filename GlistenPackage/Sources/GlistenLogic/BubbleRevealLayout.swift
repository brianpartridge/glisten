//
//  BubbleRevealLayout.swift
//  GlistenLogic
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation

/// The bubbles that cover the photo in the Bubbles reveal, built from a size and a seed.
///
/// The layout is a pure value. The same size and seed always give the same bubbles.
/// `phase(of:progress:duration:)` gives the look of one bubble for a progress value.
public struct BubbleRevealLayout: Equatable, Sendable {
    /// One bubble.
    public struct Bubble: Equatable, Identifiable, Sendable {
        public let id: Int
        /// The grid row and column. The jitter moves the center away from the grid point.
        public let row: Int
        public let column: Int
        /// The center, in points, in the coordinate space of the layout size.
        public let centerX: Double
        public let centerY: Double
        /// The emoji font size, in points. Use half of it as the radius.
        public let diameter: Double
        /// The place of this bubble in the pop order, from 0 to 1.
        ///
        /// The pop starts at progress `popStart * (1 - window)`, where `window` is
        /// `BubbleRevealLayout.popWindow(duration:)`. Then every bubble is gone at progress 1.
        public let popStart: Double

        public var radius: Double { diameter / 2 }
    }

    /// The look of one bubble at one progress value.
    public struct Phase: Equatable, Sendable {
        /// 1 is the full size and 0 is gone.
        public let scale: Double
        /// 1 is opaque and 0 is gone.
        public let opacity: Double

        public var isGone: Bool { opacity <= 0 }

        public static let visible = Phase(scale: 1, opacity: 1)
        public static let gone = Phase(scale: 0, opacity: 0)
    }

    /// The distance between grid points, in points.
    public static let spacing = 60.0
    /// The largest random move of a center away from its grid point, on each axis.
    public static let jitter = 15.0
    /// The range of bubble diameters, in points.
    public static let diameterRange = 50.0 ... 70.0
    /// The length of one pop, in seconds. The old animation used `.easeOut(duration: 0.3)`.
    public static let popDuration: TimeInterval = 0.3

    public let size: CGSize
    public let bubbles: [Bubble]

    /// Builds the bubbles for `size` from `seed`.
    ///
    /// The grid starts at the origin and ends at or after the far edge. With the jitter and the
    /// smallest radius, the outer bubbles always reach past each edge.
    public init(size: CGSize, seed: UInt64) {
        self.size = size
        let width = size.width.isFinite ? max(0, Double(size.width)) : 0
        let height = size.height.isFinite ? max(0, Double(size.height)) : 0
        let columns = Int((width / Self.spacing).rounded(.up)) + 1
        let rows = Int((height / Self.spacing).rounded(.up)) + 1
        let count = columns * rows

        var generator = SeededRandomNumberGenerator(seed: seed)

        // Give each bubble one slot in an even pop order, then shuffle the slots.
        // This keeps a steady pop rate and still looks random.
        var slots = Array(0 ..< count)
        for index in stride(from: count - 1, to: 0, by: -1) {
            slots.swapAt(index, generator.nextIndex(below: index + 1))
        }

        var bubbles: [Bubble] = []
        bubbles.reserveCapacity(count)
        for row in 0 ..< rows {
            for column in 0 ..< columns {
                let id = row * columns + column
                let centerX = Double(column) * Self.spacing + generator.next(in: -Self.jitter ... Self.jitter)
                let centerY = Double(row) * Self.spacing + generator.next(in: -Self.jitter ... Self.jitter)
                let diameter = generator.next(in: Self.diameterRange)
                // A random place inside the slot. Slot 0 starts at 0, so one bubble pops from the start.
                let offset = slots[id] == 0 ? 0 : generator.nextUnitInterval()
                let popStart = count > 1 ? min(1, (Double(slots[id]) + offset) / Double(count)) : 0
                bubbles.append(
                    Bubble(
                        id: id,
                        row: row,
                        column: column,
                        centerX: centerX,
                        centerY: centerY,
                        diameter: diameter,
                        popStart: popStart
                    )
                )
            }
        }
        self.bubbles = bubbles
    }

    /// The part of the progress range that one pop uses.
    ///
    /// A 0.3 s pop in a 120 s brush is 0.0025. In a 5 s brush it is 0.06.
    /// The value is 1 when the duration is not a positive number or is shorter than the pop.
    public static func popWindow(duration: TimeInterval) -> Double {
        guard duration.isFinite, duration > 0 else { return 1 }
        return min(1, popDuration / duration)
    }

    /// The progress value where the pop of `bubble` starts.
    public static func popStartProgress(of bubble: Bubble, duration: TimeInterval) -> Double {
        bubble.popStart * (1 - popWindow(duration: duration))
    }

    /// The look of `bubble` at `progress`.
    ///
    /// The bubble is full size until its pop starts. Then it shrinks and fades with an ease-out
    /// curve over `popWindow(duration:)`. At progress 1 every bubble is gone.
    public static func phase(of bubble: Bubble, progress: Double, duration: TimeInterval) -> Phase {
        guard progress < 1 else { return .gone }
        let window = popWindow(duration: duration)
        let start = popStartProgress(of: bubble, duration: duration)
        let linear = min(1, max(0, (progress - start) / window))
        let eased = easeOut(linear)
        return Phase(scale: 1 - eased, opacity: 1 - eased)
    }

    /// A quadratic ease-out: fast at the start and slow at the end.
    /// It is near the SwiftUI `.easeOut` curve that the old animation used.
    static func easeOut(_ value: Double) -> Double {
        let inverse = 1 - value
        return 1 - inverse * inverse
    }
}
