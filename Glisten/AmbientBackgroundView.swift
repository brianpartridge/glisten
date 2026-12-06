//
//  AmbientBackgroundView.swift
//  Glisten
//

import GlistenCore
import SwiftUI

struct AmbientBackgroundView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.parallaxTiltSource) private var parallaxTiltSource

    let accentColor: Color?
    /// The brush screen passes false. The child brushes, so a tilt has no value there.
    let isParallaxEnabled: Bool
    private let timeOfDayOverride: TimeOfDay?

    init(accentColor: Color?, isParallaxEnabled: Bool = true) {
        self.accentColor = accentColor
        self.isParallaxEnabled = isParallaxEnabled
        self.timeOfDayOverride = nil
    }

    /// Fixes the time of day, so a preview can show each palette.
    fileprivate init(accentColor: Color?, timeOfDay: TimeOfDay) {
        self.accentColor = accentColor
        self.isParallaxEnabled = true
        self.timeOfDayOverride = timeOfDay
    }

    var body: some View {
        let palette = AmbientPalette.make(
            timeOfDay: timeOfDayOverride ?? TimeOfDay.current(),
            accentColor: accentColor
        )

        ZStack {
            Color(uiColor: .systemGroupedBackground)

            LinearGradient(
                colors: palette.gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            GeometryReader { geometry in
                if reduceMotion {
                    movingLayers(palette: palette, size: geometry.size, time: 0, tilt: .zero)
                } else {
                    // One timeline drives both layers. The glow moves at most 18 points
                    // in about 30 seconds, so 30 Hz is enough for it too.
                    // Each frame reads the tilt one time. A new tilt causes no update of its own.
                    TimelineView(.animation(minimumInterval: Self.frameInterval)) { timeline in
                        movingLayers(
                            palette: palette,
                            size: geometry.size,
                            time: timeline.date.timeIntervalSinceReferenceDate,
                            tilt: isParallaxEnabled ? (parallaxTiltSource?.tilt ?? .zero) : .zero
                        )
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        // Decoration only. VoiceOver must not stop on the floating symbols.
        .accessibilityHidden(true)
    }

    /// The frame rate of the one timeline: 30 Hz.
    private static let frameInterval: TimeInterval = 1.0 / 30.0

    private func movingLayers(
        palette: AmbientPalette,
        size: CGSize,
        time: TimeInterval,
        tilt: ParallaxTilt
    ) -> some View {
        ZStack {
            AmbientGlowLayer(
                colors: palette.orbColors,
                placements: AmbientBackgroundLayout.orbPlacements(
                    in: size, time: time, animated: !reduceMotion, tilt: tilt
                )
            )

            AmbientSymbolLayer(
                symbols: palette.symbolNames,
                tintColor: palette.symbolTint,
                placements: AmbientBackgroundLayout.particlePlacements(
                    in: size, time: time, animated: !reduceMotion, tilt: tilt
                )
            )
        }
    }
}

private enum TimeOfDay: CaseIterable {
    case morning
    case afternoon
    case evening
    case night

    static func current(date: Date = Date(), calendar: Calendar = .current) -> Self {
        let hour = calendar.component(.hour, from: date)

        switch hour {
        case 5..<11:
            return .morning
        case 11..<17:
            return .afternoon
        case 17..<21:
            return .evening
        default:
            return .night
        }
    }
}

private struct AmbientPalette {
    let gradientColors: [Color]
    let orbColors: [Color]
    let symbolNames: [String]
    let symbolTint: Color

    static func make(timeOfDay: TimeOfDay, accentColor: Color?) -> AmbientPalette { // swiftlint:disable:this function_body_length
        let accent = accentColor ?? Color.blue

        switch timeOfDay {
        case .morning:
            return AmbientPalette(
                gradientColors: [
                    accent.opacity(0.12),
                    Color.yellow.opacity(0.10),
                    Color(uiColor: .systemBackground).opacity(0.94)
                ],
                orbColors: [
                    accent.opacity(0.18),
                    Color.yellow.opacity(0.16),
                    Color.orange.opacity(0.10)
                ],
                symbolNames: ["sun.max.fill", "sparkles", "circle.fill"],
                symbolTint: accent
            )
        case .afternoon:
            return AmbientPalette(
                gradientColors: [
                    accent.opacity(0.13),
                    Color.cyan.opacity(0.08),
                    Color(uiColor: .systemBackground).opacity(0.95)
                ],
                orbColors: [
                    accent.opacity(0.16),
                    Color.cyan.opacity(0.12),
                    Color.mint.opacity(0.10)
                ],
                symbolNames: ["cloud.fill", "sparkles", "circle.fill"],
                symbolTint: accent
            )
        case .evening:
            return AmbientPalette(
                gradientColors: [
                    accent.opacity(0.14),
                    Color.orange.opacity(0.10),
                    Color(uiColor: .systemBackground)
                ],
                orbColors: [
                    accent.opacity(0.18),
                    Color.orange.opacity(0.14),
                    Color.pink.opacity(0.10)
                ],
                symbolNames: ["sparkles", "moon.stars.fill", "circle.fill"],
                symbolTint: accent
            )
        case .night:
            return AmbientPalette(
                gradientColors: [
                    accent.opacity(0.12),
                    Color.indigo.opacity(0.12),
                    Color(uiColor: .systemBackground)
                ],
                orbColors: [
                    accent.opacity(0.16),
                    Color.indigo.opacity(0.16),
                    Color.blue.opacity(0.10)
                ],
                symbolNames: ["moon.stars.fill", "sparkles", "star.fill"],
                symbolTint: accent
            )
        }
    }
}

private struct AmbientGlowLayer: View {
    let colors: [Color]
    let placements: [AmbientBackgroundLayout.OrbPlacement]

    var body: some View {
        ZStack {
            ForEach(Array(zip(colors, placements).enumerated()), id: \.offset) { _, item in
                let (color, placement) = item
                Circle()
                    .fill(color)
                    .frame(width: placement.diameter, height: placement.diameter)
                    .blur(radius: 50)
                    .position(placement.center)
            }
        }
    }
}

private struct AmbientSymbolLayer: View {
    let symbols: [String]
    let tintColor: Color
    let placements: [AmbientBackgroundLayout.ParticlePlacement]

    var body: some View {
        ZStack {
            ForEach(Array(zip(AmbientBackgroundLayout.particles, placements).enumerated()), id: \.offset) { index, item in
                let (particle, placement) = item

                Image(systemName: symbols[index % symbols.count])
                    .font(.system(size: particle.size, weight: .semibold))
                    .foregroundStyle(tintColor.opacity(particle.opacity))
                    .blur(radius: particle.blur)
                    .rotationEffect(.degrees(placement.rotation))
                    .position(placement.center)
            }
        }
    }
}

#if DEBUG
private struct AmbientBackgroundPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(TimeOfDay.allCases, id: \.self) { timeOfDay in
                AmbientBackgroundView(accentColor: .blue, timeOfDay: timeOfDay)
                    .overlay {
                        Text(String(describing: timeOfDay).capitalized)
                            .font(.headline)
                    }
            }
        }
    }
}

/// Sets the tilt by hand, because the simulator gives no motion.
private struct ParallaxSliderPreview: View {
    @State private var source = ParallaxTiltSource()
    @State private var tiltX = 0.0
    @State private var tiltY = 0.0

    var body: some View {
        ZStack {
            AmbientBackgroundView(accentColor: .blue)
                .environment(\.parallaxTiltSource, source)

            VStack(spacing: 12) {
                Spacer()
                Text(tiltLabel)
                    .font(.headline)
                Slider(value: $tiltX, in: -1 ... 1) { Text("Horizontal tilt") }
                Slider(value: $tiltY, in: -1 ... 1) { Text("Vertical tilt") }
                Button("Center") {
                    tiltX = 0
                    tiltY = 0
                }
            }
            .padding()
        }
        .onChange(of: tiltX, initial: true) { updateTilt() }
        .onChange(of: tiltY) { updateTilt() }
    }

    private var tiltLabel: String {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
        return "Tilt x \(tiltX.formatted(format)), y \(tiltY.formatted(format))"
    }

    private func updateTilt() {
        source.tilt = ParallaxTilt(x: tiltX, y: tiltY)
    }
}

#Preview("Parallax tilt sliders") {
    ParallaxSliderPreview()
}

#Preview("Each time of day, light") {
    AmbientBackgroundPreview()
        .preferredColorScheme(.light)
}

#Preview("Each time of day, dark") {
    AmbientBackgroundPreview()
        .preferredColorScheme(.dark)
}
#endif
