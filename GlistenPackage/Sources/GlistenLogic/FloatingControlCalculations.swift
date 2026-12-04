//
//  FloatingControlCalculations.swift
//  Glisten
//

#if canImport(CoreGraphics)
import CoreGraphics // On Linux, Foundation has CGSize and CGPoint.
#endif
import Foundation

/// A corner of the screen where the floating brushing control rests.
public enum FloatingControlCorner: CaseIterable, Equatable, Sendable {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing

    var isTop: Bool { self == .topLeading || self == .topTrailing }
    var isLeading: Bool { self == .topLeading || self == .bottomLeading }
}

/// Layout math for the floating brushing control. All values are in the coordinate space of
/// `bounds`, the safe area of the brushing screen.
public enum FloatingControlCalculations {
    /// The diameter of the control while it rests in a corner, in points. It is the height of the
    /// legacy bottom bar: a 44 pt progress row, 12 pt spacing, a 52 pt button row, and 2 x 24 pt padding.
    public static let restingDiameter: CGFloat = 156
    /// The space between the control and the edges of `bounds`, in points.
    public static let margin: CGFloat = 20
    /// The diameter of the control during the countdown, as a fraction of the width of `bounds`.
    public static let countdownDiameterFraction: CGFloat = 0.5

    /// The center of a control with `diameter` that rests in `corner`.
    ///
    /// When `bounds` is too small for the control and its margins on an axis, the control is
    /// centered on that axis.
    public static func center(
        of corner: FloatingControlCorner,
        in bounds: CGRect,
        diameter: CGFloat = restingDiameter,
        margin: CGFloat = margin
    ) -> CGPoint {
        let inset = diameter / 2 + margin
        let centerX: CGFloat
        if bounds.width < inset * 2 {
            centerX = bounds.midX
        } else {
            centerX = corner.isLeading ? bounds.minX + inset : bounds.maxX - inset
        }
        let centerY: CGFloat
        if bounds.height < inset * 2 {
            centerY = bounds.midY
        } else {
            centerY = corner.isTop ? bounds.minY + inset : bounds.maxY - inset
        }
        return CGPoint(x: centerX, y: centerY)
    }

    /// The corner nearest to `point`.
    ///
    /// Pass the predicted end location of the drag, so a flick toward a corner selects that
    /// corner, as in a FaceTime picture in picture. A point outside `bounds` selects the
    /// corner on its side.
    public static func nearestCorner(to point: CGPoint, in bounds: CGRect) -> FloatingControlCorner {
        let isLeading = point.x < bounds.midX
        let isTop = point.y < bounds.midY
        switch (isTop, isLeading) {
        case (true, true): return .topLeading
        case (true, false): return .topTrailing
        case (false, true): return .bottomLeading
        case (false, false): return .bottomTrailing
        }
    }

    /// The positions of the ticks on the progress ring, as fractions of a full turn. There is
    /// a tick at the start, at 12 o'clock, and one tick at each milestone sound.
    public static var tickFractions: [Double] {
        [0] + BrushingCalculations.milestonePercents.map { Double($0) / 100 }
    }

    /// Whether the progress ring has reached the tick at `fraction`. The start tick is reached
    /// when the ring starts to fill.
    public static func isTickReached(_ fraction: Double, progress: Double) -> Bool {
        fraction == 0 ? progress > 0 : progress >= fraction
    }

    /// The width of the progress ring for a control with `diameter`.
    public static func ringLineWidth(diameter: CGFloat) -> CGFloat {
        max(4, (diameter * 0.08).rounded())
    }

    /// Whether the control is large in the center for `state`. It is in the center from the
    /// time the screen opens until the brush starts, so it never moves in from a corner.
    public static func isCenterLayout(_ state: BrushingState) -> Bool {
        switch state {
        case .none, .countdown: return true
        case .brushing, .completed: return false
        }
    }

    /// The diameter of the control during the countdown.
    public static func countdownDiameter(in bounds: CGRect) -> CGFloat {
        bounds.width * countdownDiameterFraction
    }

    /// The progress ring value, from 0 to 1, as a whole percent for accessibility.
    public static func progressPercent(_ progress: Double) -> Int {
        Int((min(max(progress, 0), 1) * 100).rounded(.down))
    }
}
