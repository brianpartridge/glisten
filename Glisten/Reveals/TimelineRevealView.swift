//
//  TimelineRevealView.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// Gives a reveal effect its progress from a `BrushingTimeline` at the rate that the effect asks for.
///
/// - `.tick`: the progress is the 10 Hz value in `brushingState`. No `TimelineView` runs, so a
///   simple style costs one update per brush tick.
/// - `.everyFrame`: a `TimelineView(.animation)` asks the timeline for the progress at each frame date.
///   The schedule is paused when the brush is paused or not in `.brushing`.
///
/// Before the brush starts the progress is 0. After completion it is 1.
struct TimelineRevealView: View {
    let effect: any RevealEffect
    let image: Image
    let size: CGSize
    let seed: UInt64
    let brushingState: BrushingState
    let timeline: BrushingTimeline

    init(
        effect: any RevealEffect,
        image: Image,
        size: CGSize,
        seed: UInt64,
        brushingState: BrushingState,
        timeline: BrushingTimeline
    ) {
        self.effect = effect
        self.image = image
        self.size = size
        self.seed = seed
        self.brushingState = brushingState
        self.timeline = timeline
    }

    init(
        style: ImageRevealStyle,
        image: Image,
        size: CGSize,
        seed: UInt64,
        brushingState: BrushingState,
        timeline: BrushingTimeline
    ) {
        self.init(
            effect: style.effect,
            image: image,
            size: size,
            seed: seed,
            brushingState: brushingState,
            timeline: timeline
        )
    }

    var body: some View {
        switch effect.cadence {
        case .tick:
            reveal(effect, progress: tickProgress)
        case .everyFrame:
            TimelineView(.animation(paused: !isFrameClockRunning)) { context in
                // `context.date` is the real wall clock. In the app the view model reads
                // `@Dependency(\.date.now)`, which is also the real clock, to start, pause, and resume
                // the timeline. Both dates come from one clock, so the view can read `context.date`
                // directly. Tests do not run this view, and they control the view model date.
                reveal(effect, progress: frameProgress(at: context.date))
            }
        }
    }

    /// The 10 Hz progress that the view model publishes in `.brushing(elapsed:)`.
    private var tickProgress: Double {
        BrushingCalculations.brushingProgress(state: brushingState, brushingDuration: timeline.duration)
    }

    private func frameProgress(at date: Date) -> Double {
        switch brushingState {
        case .none, .countdown: 0
        case .brushing: timeline.progress(at: date)
        case .completed: 1
        }
    }

    private var isFrameClockRunning: Bool {
        guard case .brushing = brushingState else { return false }
        return timeline.isStarted && !timeline.isPaused
    }

    private func reveal(_ effect: some RevealEffect, progress: Double) -> AnyView {
        AnyView(effect.makeBody(configuration: RevealConfiguration(
            image: image,
            size: size,
            progress: progress,
            duration: timeline.duration,
            seed: seed
        )))
    }
}

#if DEBUG
// MARK: - Per-frame preview

/// DEBUG ONLY: An `.everyFrame` effect that shows the per-frame path work.
///
/// A wipe from the leading edge with the progress value printed on it. The value changes at
/// the display rate, so a smooth count and a smooth edge show that each frame reads the timeline.
/// No app style uses it.
private struct FrameClockDebugRevealEffect: RevealEffect {
    var cadence: RevealCadence { .everyFrame }

    func makeBody(configuration: RevealConfiguration) -> some View {
        let width = configuration.size.width * configuration.progress
        configuration.filledImage
            .mask(alignment: .leading) {
                Rectangle().frame(width: width)
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(.white)
                    .frame(width: 2)
                    .offset(x: width - 1)
            }
            .overlay {
                Text(configuration.progress, format: .number.precision(.fractionLength(4)))
                    .font(.largeTitle.monospacedDigit().bold())
                    .padding()
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: 12))
            }
    }
}

/// DEBUG ONLY: Runs a real `BrushingTimeline` through `TimelineRevealView`, the same host that the
/// brush screen uses. A 10 Hz task moves `brushingState` as the view model does, so the `.tick`
/// styles can be compared with the per-frame effect.
private struct TimelineRevealPreview: View {
    private enum Choice: Hashable {
        case frameClock
        case style(ImageRevealStyle)
    }

    @State private var choice = Choice.frameClock
    @State private var brushingState = BrushingState.none
    @State private var timeline = BrushingTimeline(duration: 5)
    /// Changes on each Start, so an effect that keeps view state starts fresh. Pause and resume
    /// do not change it.
    @State private var runID = 0

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                TimelineRevealView(
                    effect: effect,
                    image: RevealPreviewHarness.testImage,
                    size: geometry.size,
                    seed: 1,
                    brushingState: brushingState,
                    timeline: timeline
                )
                .id(choice)
                .id(runID)
            }
            .clipped()
            .background(Color.black)

            controls
                .padding()
                .background(.bar)
        }
        .task { await ticks() }
    }

    private var effect: any RevealEffect {
        switch choice {
        case .frameClock: FrameClockDebugRevealEffect()
        case .style(let style): style.effect
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            Picker("Effect", selection: $choice) {
                Text("Frame clock (every frame)").tag(Choice.frameClock)
                ForEach(ImageRevealStyle.allCases, id: \.self) { style in
                    Text("\(style.rawValue) (tick)").tag(Choice.style(style))
                }
            }
            .pickerStyle(.menu)

            HStack {
                Button("Start", systemImage: "play.fill") { startButtonTapped() }
                Button(timeline.isPaused ? "Resume" : "Pause", systemImage: "pause.fill") {
                    pauseButtonTapped()
                }
                .disabled(!isBrushing)
            }

            Text(statusText)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
    }

    private var isBrushing: Bool {
        if case .brushing = brushingState { return true }
        return false
    }

    private var statusText: String {
        switch brushingState {
        case .none: "Not started"
        case .countdown: "Countdown"
        case .brushing(let elapsed): "Brushing \(elapsed.formatted(.number.precision(.fractionLength(1)))) s"
        case .completed: "Completed"
        }
    }

    private func startButtonTapped() {
        runID += 1
        timeline = BrushingTimeline(duration: 5)
        timeline.start(at: Date())
        brushingState = .brushing(elapsed: 0)
    }

    private func pauseButtonTapped() {
        if timeline.isPaused {
            timeline.resume(at: Date())
        } else {
            timeline.pause(at: Date())
        }
    }

    /// Moves `brushingState` at 10 Hz from the timeline, as the view model does.
    private func ticks() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            guard isBrushing, !timeline.isPaused else { continue }
            let date = Date()
            brushingState = timeline.isComplete(at: date) ? .completed : .brushing(elapsed: timeline.elapsed(at: date))
        }
    }
}

#Preview("Per-frame host") { TimelineRevealPreview() }
#endif
