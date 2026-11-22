//
//  FloatingBrushingControl.swift
//  Glisten
//
//  The floating brushing control (issue #72). The debug menu selects it.
//

import SwiftUI
import GlistenCore

/// A round glass pause button with a progress ring.
///
/// - During the countdown it is large in the center and shows the countdown number.
/// - During the brush it rests in a corner. Drag it to move it to another corner.
/// - On completion it emits the confetti and fades out at once.
///
/// Put it in a container that fills `bounds`. `screenOrigin` is the origin of that container
/// in the coordinate space of the confetti overlay.
struct FloatingBrushingControl: View {
    let viewModel: BrushingActivityViewModel
    let tintColor: Color
    let bounds: CGRect
    let screenOrigin: CGPoint

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGSize = .zero
    @State private var snapCount = 0

    private var ringLineWidth: CGFloat {
        FloatingControlCalculations.ringLineWidth(diameter: diameter)
    }

    private var ringGap: CGFloat { ringLineWidth / 2 }

    private var state: BrushingActivityViewModel.ViewState { viewModel.state }

    /// Large in the center before and during the countdown.
    private var isCenterLayout: Bool {
        FloatingControlCalculations.isCenterLayout(state.brushingState)
    }

    private var isBrushing: Bool {
        if case .brushing = state.brushingState { return true }
        return false
    }

    private var isCompleted: Bool { state.brushingState == .completed }

    private var isVisible: Bool {
        switch state.brushingState {
        case .none:
            return false
        case .countdown, .brushing:
            return true
        case .completed:
            return state.isFloatingControlVisible && state.imagePresentation != .zoomedFullImage
        }
    }

    private var diameter: CGFloat {
        isCenterLayout
            ? FloatingControlCalculations.countdownDiameter(in: bounds)
            : FloatingControlCalculations.restingDiameter
    }

    private var restingCenter: CGPoint {
        FloatingControlCalculations.center(of: state.floatingControlCorner, in: bounds)
    }

    private var center: CGPoint {
        if isCenterLayout {
            return CGPoint(x: bounds.midX, y: bounds.midY)
        }
        return CGPoint(x: restingCenter.x + dragOffset.width, y: restingCenter.y + dragOffset.height)
    }

    /// With Reduce Motion, a new identity for each layout makes SwiftUI cross-fade from the old
    /// layout to the new one, in place of a move.
    private var layoutIdentity: String {
        reduceMotion ? "\(isCenterLayout)-\(state.floatingControlCorner)-\(snapCount)" : "control"
    }

    private var layoutAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.5, bounce: 0.25)
    }

    var body: some View {
        // The position is inside the identity, so with Reduce Motion the old layout and the new
        // layout cross-fade in place. Without Reduce Motion the identity does not change, and the
        // position animates.
        control
            .position(center)
            .id(layoutIdentity)
            .transition(.opacity)
            .animation(layoutAnimation, value: isCenterLayout)
            .opacity(isVisible ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: isVisible)
            .allowsHitTesting(isBrushing)
            .sensoryFeedback(.impact(weight: .light), trigger: snapCount)
            .onChange(of: isCompleted) { _, completed in
                guard completed else { return }
                // Keep the drag offset. A brush can end during a drag, and the control then fades
                // out where it shows, with the confetti from that point.
                viewModel.confettiOriginChanged(to: CGPoint(
                    x: screenOrigin.x + center.x,
                    y: screenOrigin.y + center.y
                ))
            }
    }

    private var control: some View {
        ZStack {
            ProgressRing(
                timeline: state.timeline,
                isRunning: isBrushing && !state.isPaused,
                fixedProgress: isCenterLayout ? 0 : (isCompleted ? 1 : nil),
                tintColor: tintColor,
                diameter: diameter,
                lineWidth: ringLineWidth
            )

            Button {
                viewModel.pauseButtonTapped()
            } label: {
                buttonContent
                    .frame(width: buttonDiameter, height: buttonDiameter)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(accessibilityValue)
        }
        .frame(width: diameter, height: diameter)
        // A high priority gesture gets the touch before the button does, so the control follows
        // the finger. A tap moves less than the minimum distance, so the button still gets it.
        .highPriorityGesture(dragGesture, isEnabled: isBrushing)
    }

    private var buttonDiameter: CGFloat {
        diameter - 2 * (ringLineWidth + ringGap)
    }

    @ViewBuilder
    private var buttonContent: some View {
        switch state.brushingState {
        case .countdown(let remaining):
            Text("\(remaining)")
                .font(.system(size: buttonDiameter * 0.5, weight: .bold))
                .foregroundStyle(tintColor)
                .contentTransition(.numericText(countsDown: true))
        case .completed:
            // The control fades out at completion. It shows no icon.
            EmptyView()
        case .brushing, .none:
            Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                .font(.system(size: buttonDiameter * 0.4, weight: .semibold))
                .foregroundStyle(tintColor)
                .contentTransition(.symbolEffect(.replace))
        }
    }

    private var accessibilityLabel: String {
        switch state.brushingState {
        case .countdown(let remaining): return "Get ready, \(remaining)"
        case .completed: return "Brushing complete"
        case .brushing, .none: return state.isPaused ? "Resume" : "Pause"
        }
    }

    private var accessibilityValue: String {
        guard isBrushing else { return "" }
        return "\(FloatingControlCalculations.progressPercent(viewModel.brushingProgress)) percent"
    }

    private var dragGesture: some Gesture {
        // Measure in the global space. The control moves during the drag, so a local translation
        // changes as the control moves and the control does not stay under the finger.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                dragOffset = value.translation
            }
            .onEnded { value in
                let predictedEnd = CGPoint(
                    x: restingCenter.x + value.predictedEndTranslation.width,
                    y: restingCenter.y + value.predictedEndTranslation.height
                )
                let corner = FloatingControlCalculations.nearestCorner(to: predictedEnd, in: bounds)
                withAnimation(layoutAnimation) {
                    dragOffset = .zero
                    viewModel.floatingControlSnapped(to: corner)
                    snapCount += 1
                }
            }
    }
}

/// The clock-style progress ring in the profile tint color. It starts at 12 o'clock.
///
/// The track has a tick at the start, 12 o'clock, and at each milestone sound: 25, 50, and
/// 75 percent. A tick turns white
/// when the ring reaches it, at the same time as its sound.
///
/// Only this view updates on each frame while the brush runs.
struct ProgressRing: View {
    let timeline: BrushingTimeline
    let isRunning: Bool
    /// A progress to show in place of the timeline value, for the countdown and completion.
    let fixedProgress: Double?
    let tintColor: Color
    let diameter: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        TimelineView(.animation(paused: !isRunning)) { context in
            ring(progress: fixedProgress ?? timeline.progress(at: context.date))
        }
    }

    private func ring(progress: Double) -> some View {
        ZStack {
            // The track is dark glass, so it shows on light and dark photos.
            Color.clear
                .glassEffect(
                    .regular.tint(.black.opacity(0.35)),
                    in: Circle().inset(by: lineWidth / 2).stroke(lineWidth: lineWidth)
                )
            Circle()
                .trim(from: 0, to: progress)
                .stroke(tintColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .padding(lineWidth / 2)
            ForEach(FloatingControlCalculations.tickFractions, id: \.self) { fraction in
                tick(at: fraction, isReached: FloatingControlCalculations.isTickReached(fraction, progress: progress))
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// A short line across the track. It points to the center of the ring.
    private func tick(at fraction: Double, isReached: Bool) -> some View {
        Capsule()
            .fill(isReached ? Color.white : Color.gray.opacity(0.6))
            .frame(width: max(2, lineWidth * 0.3), height: lineWidth)
            .offset(y: -(diameter - lineWidth) / 2)
            .rotationEffect(.degrees(fraction * 360))
    }
}
