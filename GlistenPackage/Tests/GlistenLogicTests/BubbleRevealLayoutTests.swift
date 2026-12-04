//
//  BubbleRevealLayoutTests.swift
//  GlistenCoreTests
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation
import Testing
@testable import GlistenLogic

struct BubbleRevealLayoutTests {
    private static let phoneSize = CGSize(width: 402, height: 874)
    private static let durations: [TimeInterval] = [5, 120]
    private static let seeds: [UInt64] = [0, 1, 42, 0xDEAD_BEEF, .max]

    // MARK: - Determinism

    @Test func sameSizeAndSeedGiveTheSameLayout() {
        let first = BubbleRevealLayout(size: Self.phoneSize, seed: 42)
        let second = BubbleRevealLayout(size: Self.phoneSize, seed: 42)
        #expect(first == second)
    }

    @Test func anotherSeedGivesAnotherLayout() {
        let first = BubbleRevealLayout(size: Self.phoneSize, seed: 42)
        let second = BubbleRevealLayout(size: Self.phoneSize, seed: 43)
        #expect(first.bubbles.count == second.bubbles.count)
        #expect(first.bubbles.map(\.centerX) != second.bubbles.map(\.centerX))
        #expect(first.bubbles.map(\.popStart) != second.bubbles.map(\.popStart))
    }

    @Test func bubbleIDsAreUnique() {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 42)
        #expect(Set(layout.bubbles.map(\.id)).count == layout.bubbles.count)
    }

    // MARK: - Shape

    @Test func gridMatchesTheOldDensity() {
        // ceil(402 / 60) + 1 = 8 columns, ceil(874 / 60) + 1 = 16 rows.
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 1)
        #expect(layout.bubbles.count == 8 * 16)
    }

    @Test(arguments: seeds)
    func bubblesStayInsideTheirRanges(seed: UInt64) {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: seed)
        let spacing = BubbleRevealLayout.spacing
        let jitter = BubbleRevealLayout.jitter
        for bubble in layout.bubbles {
            #expect(BubbleRevealLayout.diameterRange.contains(bubble.diameter))
            #expect(abs(bubble.centerX - Double(bubble.column) * spacing) <= jitter)
            #expect(abs(bubble.centerY - Double(bubble.row) * spacing) <= jitter)
            #expect(bubble.popStart >= 0 && bubble.popStart <= 1)
        }
    }

    @Test(arguments: seeds)
    func layoutCoversTheFullSize(seed: UInt64) {
        let size = Self.phoneSize
        let layout = BubbleRevealLayout(size: size, seed: seed)
        let rows = Dictionary(grouping: layout.bubbles, by: \.row)
        let columns = Dictionary(grouping: layout.bubbles, by: \.column)

        // Each row reaches past the left and right edges.
        for (row, bubbles) in rows {
            let left = bubbles.map { $0.centerX - $0.radius }.min() ?? .infinity
            let right = bubbles.map { $0.centerX + $0.radius }.max() ?? -.infinity
            #expect(left <= 0, "row \(row) leaves a gap at the left edge")
            #expect(right >= Double(size.width), "row \(row) leaves a gap at the right edge")
        }
        // Each column reaches past the top and bottom edges.
        for (column, bubbles) in columns {
            let top = bubbles.map { $0.centerY - $0.radius }.min() ?? .infinity
            let bottom = bubbles.map { $0.centerY + $0.radius }.max() ?? -.infinity
            #expect(top <= 0, "column \(column) leaves a gap at the top edge")
            #expect(bottom >= Double(size.height), "column \(column) leaves a gap at the bottom edge")
        }
        // Neighbor bubbles in a row or a column are never farther apart than one spacing plus the jitter.
        let maxStep = BubbleRevealLayout.spacing + 2 * BubbleRevealLayout.jitter
        for bubbles in rows.values {
            let centers = bubbles.sorted { $0.column < $1.column }.map(\.centerX)
            for (left, right) in zip(centers, centers.dropFirst()) {
                #expect(right - left <= maxStep)
            }
        }
    }

    @Test func layoutCoversASizeThatIsAMultipleOfTheSpacing() {
        let size = CGSize(width: 360, height: 600)
        let layout = BubbleRevealLayout(size: size, seed: 3)
        let right = layout.bubbles.map { $0.centerX + $0.radius }.max() ?? 0
        let bottom = layout.bubbles.map { $0.centerY + $0.radius }.max() ?? 0
        #expect(right >= 360)
        #expect(bottom >= 600)
    }

    @Test func zeroSizeGivesOneBubble() {
        let layout = BubbleRevealLayout(size: .zero, seed: 1)
        #expect(layout.bubbles.count == 1)
    }

    @Test func popOrderIsSpreadEvenly() {
        // One pop start in each 1/n slot of the order.
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 5)
        let count = layout.bubbles.count
        let slots = layout.bubbles.map { min(count - 1, Int($0.popStart * Double(count))) }
        #expect(Set(slots).count == count)
        #expect(layout.bubbles.contains { $0.popStart == 0 })
    }

    // MARK: - Phase

    @Test(arguments: seeds, durations)
    func everyBubbleIsVisibleAtZero(seed: UInt64, duration: TimeInterval) {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: seed)
        for bubble in layout.bubbles {
            #expect(BubbleRevealLayout.phase(of: bubble, progress: 0, duration: duration) == .visible)
        }
    }

    @Test(arguments: seeds, durations)
    func everyBubbleIsGoneAtOne(seed: UInt64, duration: TimeInterval) {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: seed)
        for bubble in layout.bubbles {
            let phase = BubbleRevealLayout.phase(of: bubble, progress: 1, duration: duration)
            #expect(phase == .gone)
            #expect(phase.isGone)
        }
    }

    @Test(arguments: durations)
    func everyBubbleIsGoneOneWindowBeforeTheEnd(duration: TimeInterval) {
        // The last pop starts at 1 - window at the latest, so it ends at 1 at the latest.
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 9)
        let nearEnd = 1 - 1e-9
        for bubble in layout.bubbles {
            let phase = BubbleRevealLayout.phase(of: bubble, progress: nearEnd, duration: duration)
            #expect(phase.opacity < 1e-3)
        }
    }

    @Test(arguments: durations)
    func phaseIsMonotonicInProgress(duration: TimeInterval) {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 11)
        let steps = 4_000
        for bubble in layout.bubbles.prefix(32) {
            var previous = BubbleRevealLayout.Phase.visible
            for step in 0 ... steps {
                let progress = Double(step) / Double(steps)
                let phase = BubbleRevealLayout.phase(of: bubble, progress: progress, duration: duration)
                #expect(phase.scale <= previous.scale)
                #expect(phase.opacity <= previous.opacity)
                previous = phase
            }
        }
    }

    @Test func popWindowScalesWithTheDuration() {
        #expect(abs(BubbleRevealLayout.popWindow(duration: 120) - 0.0025) < 1e-12)
        #expect(abs(BubbleRevealLayout.popWindow(duration: 5) - 0.06) < 1e-12)
        let ratio = BubbleRevealLayout.popWindow(duration: 5) / BubbleRevealLayout.popWindow(duration: 120)
        #expect(abs(ratio - 24) < 1e-9)
    }

    @Test func popWindowIsOneForAnInvalidOrShortDuration() {
        #expect(BubbleRevealLayout.popWindow(duration: 0) == 1)
        #expect(BubbleRevealLayout.popWindow(duration: -5) == 1)
        #expect(BubbleRevealLayout.popWindow(duration: .infinity) == 1)
        #expect(BubbleRevealLayout.popWindow(duration: 0.1) == 1)
    }

    @Test(arguments: durations)
    func onePopTakesOneWindowOfProgress(duration: TimeInterval) {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 13)
        let bubble = layout.bubbles.first { $0.popStart > 0.2 && $0.popStart < 0.8 }!
        let start = BubbleRevealLayout.popStartProgress(of: bubble, duration: duration)
        let window = BubbleRevealLayout.popWindow(duration: duration)

        #expect(BubbleRevealLayout.phase(of: bubble, progress: start, duration: duration) == .visible)
        let middle = BubbleRevealLayout.phase(of: bubble, progress: start + window / 2, duration: duration)
        #expect(middle.scale > 0 && middle.scale < 1)
        #expect(BubbleRevealLayout.phase(of: bubble, progress: start + window, duration: duration).isGone)
    }

    @Test func popUsesAnEaseOutCurve() {
        // Halfway through the pop, an ease-out curve is more than halfway done.
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 13)
        let bubble = layout.bubbles.first { $0.popStart > 0.2 && $0.popStart < 0.8 }!
        let start = BubbleRevealLayout.popStartProgress(of: bubble, duration: 120)
        let window = BubbleRevealLayout.popWindow(duration: 120)
        let middle = BubbleRevealLayout.phase(of: bubble, progress: start + window / 2, duration: 120)
        #expect(abs(middle.scale - 0.25) < 1e-6)
    }

    @Test func progressOutsideTheRangeIsClamped() {
        let layout = BubbleRevealLayout(size: Self.phoneSize, seed: 1)
        for bubble in layout.bubbles {
            #expect(BubbleRevealLayout.phase(of: bubble, progress: -0.5, duration: 120) == .visible)
            #expect(BubbleRevealLayout.phase(of: bubble, progress: 1.5, duration: 120) == .gone)
        }
    }
}
