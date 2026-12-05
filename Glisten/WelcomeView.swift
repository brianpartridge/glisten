//
//  WelcomeView.swift
//  Glisten
//

import SwiftUI

struct WelcomeView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentPage = 0
    let onComplete: () -> Void

    private let pages: [WelcomePage] = [
        WelcomePage(
            symbolName: "sparkles",
            symbolColor: .blue,
            accentSymbols: ["sparkles", "star.fill", "circle.fill"],
            headline: "Make Brushing Fun",
            body: "Encourage dental health by revealing a favorite photo with every brush."
        ),
        WelcomePage(
            symbolName: "timer",
            symbolColor: .orange,
            accentSymbols: ["timer", "sparkles", "circle.fill"],
            headline: "Dentist Recommended",
            // A user-facing string stays on one line, so a search finds it.
            // swiftlint:disable:next line_length
            body: "The American Dental Association recommends brushing for 2 minutes, morning and evening. Glisten makes every second count."
        ),
        WelcomePage(
            symbolName: "photo.on.rectangle.angled",
            symbolColor: .purple,
            accentSymbols: ["photo", "heart.fill", "circle.fill"],
            headline: "Use Your Photos",
            // A user-facing string stays on one line, so a search finds it.
            // swiftlint:disable:next line_length
            body: "Create a Photos Album with pets, characters, family, or anything the Brusher loves. Glisten will reveal a new one each time."
        ),
        WelcomePage(
            symbolName: "person.crop.circle.badge.plus",
            symbolColor: .green,
            accentSymbols: ["person.crop.circle.fill", "star.fill", "checkmark.circle.fill"],
            headline: "Add a Brusher",
            body: "Privacy matters. Your data belongs to you and remains on this device."
        )
    ]

    var body: some View {
        ZStack(alignment: .topTrailing) {
            WelcomeAmbientBackground(
                page: pages[currentPage],
                reduceMotion: reduceMotion
            )

            TabView(selection: $currentPage) {
                ForEach(pages.indices, id: \.self) { index in
                    welcomePageView(pages[index], isLast: index == pages.count - 1)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button("Skip") {
                onComplete()
            }
            .font(.body)
            .foregroundStyle(.secondary)
            .padding(.trailing, 24)
            .padding(.top, 16)
        }
        .background(Color(uiColor: .systemBackground))
    }

    private func welcomePageView(_ page: WelcomePage, isLast: Bool) -> some View {
        VStack(spacing: 24) {
            Spacer()

            WelcomeHeroSymbol(page: page, reduceMotion: reduceMotion)
                .padding(.bottom, 8)

            Text(page.headline)
                .font(.title)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)

            Text(page.body)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Spacer()

            if isLast {
                Button {
                    onComplete()
                } label: {
                    Text("Get Started")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(page.symbolColor)
                        .cornerRadius(14)
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 60)
            } else {
                Color.clear.frame(height: 100)
            }
        }
    }
}

private struct WelcomePage {
    let symbolName: String
    let symbolColor: Color
    let accentSymbols: [String]
    let headline: String
    let body: String
}

private struct WelcomeHeroSymbol: View {
    let page: WelcomePage
    let reduceMotion: Bool

    var body: some View {
        Group {
            if reduceMotion {
                heroSymbol(time: 0)
            } else {
                TimelineView(.animation) { timeline in
                    heroSymbol(time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .frame(width: 140, height: 140)
        // The headline below says the same thing.
        .accessibilityHidden(true)
    }

    private func heroSymbol(time: TimeInterval) -> some View {
        let bobble = reduceMotion ? 0 : sin(time * 1.3) * 6
        let scale = reduceMotion ? 1.0 : 1.0 + (sin(time * 1.1) * 0.03)

        return ZStack {
            Circle()
                .fill(page.symbolColor.opacity(0.10))
                .frame(width: 124, height: 124)

            Circle()
                .stroke(page.symbolColor.opacity(0.14), lineWidth: 1)
                .frame(width: 136, height: 136)

            Image(systemName: page.symbolName)
                .font(.system(size: 62, weight: .medium))
                .foregroundStyle(page.symbolColor)
        }
        .scaleEffect(scale)
        .offset(y: bobble)
    }
}

private struct WelcomeAmbientBackground: View {
    let page: WelcomePage
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)

            LinearGradient(
                colors: [
                    page.symbolColor.opacity(0.10),
                    page.symbolColor.opacity(0.04),
                    .clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            WelcomeGlowOrbs(color: page.symbolColor, reduceMotion: reduceMotion)

            WelcomeParticleField(
                symbolNames: page.accentSymbols,
                tintColor: page.symbolColor,
                reduceMotion: reduceMotion
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: page.headline)
        // Decoration only. VoiceOver must not stop on the floating symbols.
        .accessibilityHidden(true)
    }
}

private struct WelcomeGlowOrbs: View {
    let color: Color
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geometry in
            Group {
                if reduceMotion {
                    orbLayer(in: geometry.size, time: 0)
                } else {
                    TimelineView(.animation) { timeline in
                        orbLayer(in: geometry.size, time: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func orbLayer(in size: CGSize, time: TimeInterval) -> some View {
        ZStack {
            orb(
                diameter: size.width * 0.72,
                x: size.width * 0.22 + CGFloat(reduceMotion ? 0 : cos(time * 0.25) * 18),
                y: size.height * 0.18 + CGFloat(reduceMotion ? 0 : sin(time * 0.22) * 14),
                opacity: 0.13
            )

            orb(
                diameter: size.width * 0.54,
                x: size.width * 0.82 + CGFloat(reduceMotion ? 0 : sin(time * 0.28 + 1.2) * 20),
                y: size.height * 0.44 + CGFloat(reduceMotion ? 0 : cos(time * 0.21 + 0.8) * 16),
                opacity: 0.09
            )

            orb(
                diameter: size.width * 0.46,
                x: size.width * 0.50 + CGFloat(reduceMotion ? 0 : sin(time * 0.24 + 2.1) * 14),
                y: size.height * 0.86 + CGFloat(reduceMotion ? 0 : cos(time * 0.19 + 1.4) * 12),
                opacity: 0.07
            )
        }
    }

    private func orb(diameter: CGFloat, x: CGFloat, y: CGFloat, opacity: Double) -> some View {
        Circle()
            .fill(color.opacity(opacity))
            .frame(width: diameter, height: diameter)
            .blur(radius: 36)
            .position(x: x, y: y)
    }
}

private struct WelcomeParticleField: View {
    let symbolNames: [String]
    let tintColor: Color
    let reduceMotion: Bool

    private let particles = WelcomeParticle.defaults

    var body: some View {
        GeometryReader { geometry in
            Group {
                if reduceMotion {
                    particleLayer(in: geometry.size, time: 0)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        particleLayer(in: geometry.size, time: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func particleLayer(in size: CGSize, time: TimeInterval) -> some View {
        ZStack {
            ForEach(Array(particles.enumerated()), id: \.element.id) { index, particle in
                let symbolName = symbolNames[index % symbolNames.count]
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

private struct WelcomeParticle: Identifiable {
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
        let yMotion = animated ? cos(time * (speed * 0.92) + phase) * driftY * size.height : 0

        return CGPoint(
            x: baseX * size.width + xMotion,
            y: baseY * size.height + yMotion
        )
    }

    func rotation(time: TimeInterval, animated: Bool) -> Double {
        guard animated else { return 0 }
        return sin(time * speed + phase) * rotationRange
    }

    static let defaults: [WelcomeParticle] = [
        // A table of values reads best with one row on each line.
        // swiftlint:disable line_length
        WelcomeParticle(baseX: 0.14, baseY: 0.16, driftX: 0.025, driftY: 0.020, size: 12, opacity: 0.15, blur: 0, speed: 0.60, phase: 0.2, rotationRange: 14),
        WelcomeParticle(baseX: 0.82, baseY: 0.14, driftX: 0.020, driftY: 0.026, size: 16, opacity: 0.12, blur: 0, speed: 0.50, phase: 1.8, rotationRange: 12),
        WelcomeParticle(baseX: 0.22, baseY: 0.30, driftX: 0.018, driftY: 0.020, size: 10, opacity: 0.10, blur: 0.5, speed: 0.64, phase: 2.4, rotationRange: 18),
        WelcomeParticle(baseX: 0.88, baseY: 0.34, driftX: 0.018, driftY: 0.022, size: 14, opacity: 0.10, blur: 0, speed: 0.54, phase: 0.7, rotationRange: 16),
        WelcomeParticle(baseX: 0.10, baseY: 0.46, driftX: 0.020, driftY: 0.018, size: 18, opacity: 0.08, blur: 1.2, speed: 0.58, phase: 3.0, rotationRange: 10),
        WelcomeParticle(baseX: 0.76, baseY: 0.52, driftX: 0.014, driftY: 0.020, size: 12, opacity: 0.12, blur: 0, speed: 0.68, phase: 2.1, rotationRange: 18),
        WelcomeParticle(baseX: 0.28, baseY: 0.64, driftX: 0.016, driftY: 0.022, size: 14, opacity: 0.09, blur: 0.6, speed: 0.56, phase: 4.0, rotationRange: 10),
        WelcomeParticle(baseX: 0.92, baseY: 0.68, driftX: 0.018, driftY: 0.020, size: 11, opacity: 0.12, blur: 0, speed: 0.48, phase: 5.1, rotationRange: 14),
        WelcomeParticle(baseX: 0.16, baseY: 0.78, driftX: 0.020, driftY: 0.016, size: 15, opacity: 0.08, blur: 1.4, speed: 0.52, phase: 1.2, rotationRange: 12),
        WelcomeParticle(baseX: 0.70, baseY: 0.84, driftX: 0.016, driftY: 0.014, size: 13, opacity: 0.10, blur: 0, speed: 0.62, phase: 2.9, rotationRange: 16)
        // swiftlint:enable line_length
    ]
}

#Preview {
    WelcomeView(onComplete: {})
}
