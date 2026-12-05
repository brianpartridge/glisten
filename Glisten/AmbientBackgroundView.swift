//
//  AmbientBackgroundView.swift
//  Glisten
//

import SwiftUI

struct AmbientBackgroundView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let accentColor: Color?
    private let timeOfDayOverride: TimeOfDay?

    init(accentColor: Color?) {
        self.accentColor = accentColor
        self.timeOfDayOverride = nil
    }

    /// Fixes the time of day, so a preview can show each palette.
    fileprivate init(accentColor: Color?, timeOfDay: TimeOfDay) {
        self.accentColor = accentColor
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

            AmbientGlowLayer(
                colors: palette.orbColors,
                reduceMotion: reduceMotion
            )

            AmbientSymbolLayer(
                symbols: palette.symbolNames,
                tintColor: palette.symbolTint,
                reduceMotion: reduceMotion
            )
        }
        .ignoresSafeArea()
        // Decoration only. VoiceOver must not stop on the floating symbols.
        .accessibilityHidden(true)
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
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geometry in
            Group {
                if reduceMotion {
                    glowLayer(in: geometry.size, time: 0)
                } else {
                    TimelineView(.animation) { timeline in
                        glowLayer(in: geometry.size, time: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func glowLayer(in size: CGSize, time: TimeInterval) -> some View {
        ZStack {
            ambientOrb(
                color: colors[0],
                diameter: size.width * 0.80,
                x: size.width * 0.18 + CGFloat(reduceMotion ? 0 : cos(time * 0.20) * 18),
                y: size.height * 0.12 + CGFloat(reduceMotion ? 0 : sin(time * 0.18) * 16)
            )

            ambientOrb(
                color: colors[1],
                diameter: size.width * 0.58,
                x: size.width * 0.84 + CGFloat(reduceMotion ? 0 : sin(time * 0.22 + 1.0) * 16),
                y: size.height * 0.36 + CGFloat(reduceMotion ? 0 : cos(time * 0.19 + 0.8) * 18)
            )

            ambientOrb(
                color: colors[2],
                diameter: size.width * 0.52,
                x: size.width * 0.42 + CGFloat(reduceMotion ? 0 : sin(time * 0.17 + 2.2) * 14),
                y: size.height * 0.88 + CGFloat(reduceMotion ? 0 : cos(time * 0.16 + 1.4) * 12)
            )
        }
    }

    private func ambientOrb(color: Color, diameter: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: diameter, height: diameter)
            .blur(radius: 50)
            .position(x: x, y: y)
    }
}

private struct AmbientSymbolLayer: View {
    let symbols: [String]
    let tintColor: Color
    let reduceMotion: Bool

    private let particles = AmbientParticle.defaults

    var body: some View {
        GeometryReader { geometry in
            Group {
                if reduceMotion {
                    symbolLayer(in: geometry.size, time: 0)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        symbolLayer(in: geometry.size, time: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func symbolLayer(in size: CGSize, time: TimeInterval) -> some View {
        ZStack {
            ForEach(Array(particles.enumerated()), id: \.element.id) { index, particle in
                let symbolName = symbols[index % symbols.count]
                let position = particle.position(in: size, time: time, animated: !reduceMotion)

                Image(systemName: symbolName)
                    .font(.system(size: particle.size, weight: .semibold))
                    .foregroundStyle(tintColor.opacity(particle.opacity))
                    .blur(radius: particle.blur)
                    .rotationEffect(.degrees(particle.rotation(time: time, animated: !reduceMotion)))
                    .position(position)
            }
        }
    }
}

private struct AmbientParticle: Identifiable {
    let id = UUID()
    let baseX: CGFloat
    let baseY: CGFloat
    let driftX: CGFloat
    let driftY: CGFloat
    let size: CGFloat
    let opacity: Double
    let blur: CGFloat
    let speed: Double
    let phase: Double
    let rotationRange: Double

    func position(in size: CGSize, time: TimeInterval, animated: Bool) -> CGPoint {
        let xMotion = animated ? sin(time * speed + phase) * driftX * size.width : 0
        let yMotion = animated ? cos(time * (speed * 0.88) + phase) * driftY * size.height : 0

        return CGPoint(
            x: baseX * size.width + xMotion,
            y: baseY * size.height + yMotion
        )
    }

    func rotation(time: TimeInterval, animated: Bool) -> Double {
        guard animated else { return 0 }
        return sin(time * speed + phase) * rotationRange
    }

    static let defaults: [AmbientParticle] = [
        // A table of values reads best with one row on each line.
        // swiftlint:disable line_length
        AmbientParticle(baseX: 0.12, baseY: 0.14, driftX: 0.018, driftY: 0.018, size: 14, opacity: 0.10, blur: 0, speed: 0.44, phase: 0.4, rotationRange: 10),
        AmbientParticle(baseX: 0.88, baseY: 0.18, driftX: 0.016, driftY: 0.020, size: 16, opacity: 0.09, blur: 0, speed: 0.38, phase: 1.8, rotationRange: 12),
        AmbientParticle(baseX: 0.20, baseY: 0.42, driftX: 0.014, driftY: 0.016, size: 12, opacity: 0.08, blur: 0.8, speed: 0.46, phase: 2.6, rotationRange: 14),
        AmbientParticle(baseX: 0.84, baseY: 0.54, driftX: 0.015, driftY: 0.017, size: 18, opacity: 0.07, blur: 1.2, speed: 0.40, phase: 3.4, rotationRange: 8),
        AmbientParticle(baseX: 0.18, baseY: 0.78, driftX: 0.017, driftY: 0.014, size: 13, opacity: 0.09, blur: 0, speed: 0.42, phase: 4.2, rotationRange: 12),
        AmbientParticle(baseX: 0.70, baseY: 0.86, driftX: 0.014, driftY: 0.012, size: 11, opacity: 0.08, blur: 0, speed: 0.48, phase: 5.0, rotationRange: 10)
        // swiftlint:enable line_length
    ]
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

#Preview("Each time of day, light") {
    AmbientBackgroundPreview()
        .preferredColorScheme(.light)
}

#Preview("Each time of day, dark") {
    AmbientBackgroundPreview()
        .preferredColorScheme(.dark)
}
#endif
