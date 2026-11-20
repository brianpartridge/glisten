//
//  RevealPreviewHarness.swift
//  Glisten
//

#if DEBUG
import SwiftUI
import UIKit
import GlistenCore

/// A preview tool to scrub and play a reveal.
///
/// The slider moves the six simple styles forward and backward.
/// TEMPORARY: The Bubbles and Flip adapters keep their own state, so they only move forward.
/// A new seed, a new duration, or a new style resets them. Phases 3 and 4 of issue #22 remove this limit.
struct RevealPreviewHarness: View {
    private let isStylePickerVisible: Bool

    @State private var style: ImageRevealStyle
    @State private var progress = 0.0
    @State private var isPlaying = false
    @State private var speed = PlaybackSpeed.normal
    @State private var duration = PreviewDuration.simulator
    @State private var seed: UInt64 = 1
    /// The last timeline date that playback used. `nil` until the first frame after Play.
    @State private var playbackBaseline: Date?
    /// Changes when Play starts again from the end, so a stateful adapter starts fresh.
    @State private var replayCount = 0

    /// Shows one style.
    init(style: ImageRevealStyle) {
        isStylePickerVisible = false
        _style = State(initialValue: style)
    }

    /// Shows all styles with a style picker.
    init() {
        isStylePickerVisible = true
        _style = State(initialValue: .fade)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                TimelineView(.animation(paused: !isPlaying)) { context in
                    RevealView(
                        style: style,
                        configuration: RevealConfiguration(
                            image: Self.testImage,
                            size: geometry.size,
                            progress: progress,
                            duration: duration.seconds,
                            seed: seed
                        )
                    )
                    .id(resetIdentity)
                    .onChange(of: context.date) { _, newDate in
                        timelineAdvanced(to: newDate)
                    }
                }
            }
            .clipped()
            .background(Color.black)
            // The stateful adapters start again at a new identity, so progress starts again too.
            .onChange(of: resetIdentity) { progress = 0 }

            controls
                .padding()
                .background(.bar)
        }
    }

    private var resetIdentity: ResetIdentity {
        ResetIdentity(style: style, duration: duration, seed: seed, replayCount: replayCount)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if isStylePickerVisible {
                Picker("Style", selection: $style) {
                    ForEach(ImageRevealStyle.allCases, id: \.self) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Slider(value: $progress, in: 0...1)
                Text(progress, format: .percent.precision(.fractionLength(1)))
                    .monospacedDigit()
                    .frame(width: 64, alignment: .trailing)
            }

            HStack {
                Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    playButtonTapped()
                }
                .labelStyle(.iconOnly)

                Picker("Speed", selection: $speed) {
                    ForEach(PlaybackSpeed.allCases, id: \.self) { speed in
                        Text(speed.title).tag(speed)
                    }
                }
                .pickerStyle(.segmented)
            }

            HStack {
                Picker("Duration", selection: $duration) {
                    ForEach(PreviewDuration.allCases, id: \.self) { duration in
                        Text(duration.title).tag(duration)
                    }
                }
                .pickerStyle(.segmented)

                Button("New Seed", systemImage: "dice") {
                    seed = UInt64.random(in: .min ... .max)
                }
            }

            Text("Seed \(String(seed, radix: 16))")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
        }
    }

    private func playButtonTapped() {
        if !isPlaying && progress >= 1 {
            progress = 0
            replayCount += 1
        }
        playbackBaseline = nil
        isPlaying.toggle()
    }

    private func timelineAdvanced(to date: Date) {
        guard isPlaying else { return }
        // Measure from the first frame after Play, so paused time does not move progress.
        guard let baseline = playbackBaseline else {
            playbackBaseline = date
            return
        }
        playbackBaseline = date
        let interval = date.timeIntervalSince(baseline)
        guard interval > 0 else { return }
        progress = min(1, progress + interval * speed.multiplier / duration.seconds)
        if progress >= 1 {
            isPlaying = false
        }
    }
}

private struct ResetIdentity: Hashable {
    let style: ImageRevealStyle
    let duration: PreviewDuration
    let seed: UInt64
    let replayCount: Int
}

private enum PlaybackSpeed: CaseIterable {
    case normal, fast, veryFast

    var multiplier: Double {
        switch self {
        case .normal: 1
        case .fast: 4
        case .veryFast: 24
        }
    }

    var title: String {
        "\(Int(multiplier))x"
    }
}

private enum PreviewDuration: CaseIterable {
    case simulator, device

    var seconds: TimeInterval {
        switch self {
        case .simulator: 5
        case .device: 120
        }
    }

    var title: String {
        "\(Int(seconds)) s"
    }
}

// MARK: - Test image

extension RevealPreviewHarness {
    /// A numbered grid on a gradient. Tile placement errors are easy to see on it.
    static let testImage: Image = Image(uiImage: makeTestImage())

    private static func makeTestImage() -> UIImage {
        let columns = 6
        let rows = 10
        let size = CGSize(width: 600, height: 1000)
        let cellWidth = size.width / CGFloat(columns)
        let cellHeight = size.height / CGFloat(rows)

        return UIGraphicsImageRenderer(size: size).image { context in
            let cgContext = context.cgContext
            let colors = [UIColor.systemTeal.cgColor, UIColor.systemPurple.cgColor, UIColor.systemOrange.cgColor]
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: [0, 0.5, 1]
            ) {
                cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }

            UIColor.white.withAlphaComponent(0.8).setStroke()
            for row in 0..<rows {
                for column in 0..<columns {
                    let cell = CGRect(
                        x: CGFloat(column) * cellWidth,
                        y: CGFloat(row) * cellHeight,
                        width: cellWidth,
                        height: cellHeight
                    )
                    let path = UIBezierPath(rect: cell)
                    path.lineWidth = 2
                    path.stroke()

                    let label = "\(row * columns + column + 1)" as NSString
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 36, weight: .bold),
                        .foregroundColor: UIColor.white
                    ]
                    let labelSize = label.size(withAttributes: attributes)
                    label.draw(
                        at: CGPoint(x: cell.midX - labelSize.width / 2, y: cell.midY - labelSize.height / 2),
                        withAttributes: attributes
                    )
                }
            }
        }
    }
}

// MARK: - Previews

#Preview("All styles") { RevealPreviewHarness() }
#Preview("Fade") { RevealPreviewHarness(style: .fade) }
#Preview("Blur") { RevealPreviewHarness(style: .blur) }
#Preview("Pixelate") { RevealPreviewHarness(style: .pixelate) }
#Preview("Zoom") { RevealPreviewHarness(style: .zoom) }
#Preview("Slide Up") { RevealPreviewHarness(style: .slideUp) }
#Preview("Slide Down") { RevealPreviewHarness(style: .slideDown) }
#Preview("Bubbles") { RevealPreviewHarness(style: .bubbles) }
#Preview("Flip") { RevealPreviewHarness(style: .flip) }
#endif
