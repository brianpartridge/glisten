//
//  BubblesAdapterRevealEffect.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// TEMPORARY: Wraps the original Bubbles views without a behavior change.
///
/// `BubbleOverlayView` keeps `@State` and reacts to progress changes, so it only moves forward.
/// It ignores `seed`. Phase 3 of issue #22 replaces this adapter with a pure effect.
struct BubblesAdapterRevealEffect: RevealEffect {
    func makeBody(configuration: RevealConfiguration) -> some View {
        ZStack {
            let blurRadius = (1.0 - configuration.progress) * 50.0
            configuration.filledImage.blur(radius: blurRadius)
            BubbleOverlayView(progress: configuration.progress, size: configuration.size)
        }
    }
}

// MARK: - Bubble Overlay View

struct BubbleOverlayView: View {
    let progress: Double
    let size: CGSize

    @State private var bubbles: [BubbleItem] = []

    var body: some View {
        ZStack {
            ForEach(bubbles) { bubble in
                Text("🫧")
                    .font(.system(size: bubble.size))
                    .position(x: bubble.x, y: bubble.y)
                    .scaleEffect(bubble.scale)
                    .opacity(bubble.opacity)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            generateBubbles()
        }
        .onChange(of: progress) { oldValue, newValue in
            updateBubbles(for: newValue)
        }
    }

    private func generateBubbles() {
        var newBubbles: [BubbleItem] = []
        let bubbleSize: CGFloat = 60

        let columns = Int(ceil(size.width / bubbleSize)) + 1
        let rows = Int(ceil(size.height / bubbleSize)) + 1

        var id = 0
        for row in 0..<rows {
            for col in 0..<columns {
                let baseX = CGFloat(col) * bubbleSize + bubbleSize / 2
                let baseY = CGFloat(row) * bubbleSize + bubbleSize / 2
                let randomOffsetX = CGFloat.random(in: -15...15)
                let randomOffsetY = CGFloat.random(in: -15...15)

                let bubble = BubbleItem(
                    id: id,
                    x: baseX + randomOffsetX,
                    y: baseY + randomOffsetY,
                    size: CGFloat.random(in: 50...70),
                    popThreshold: Double.random(in: 0...1),
                    scale: 1.0,
                    opacity: 1.0
                )
                newBubbles.append(bubble)
                id += 1
            }
        }

        bubbles = newBubbles
    }

    private func updateBubbles(for progress: Double) {
        for index in bubbles.indices {
            if progress >= 1.0 {
                withAnimation(.easeOut(duration: 0.3)) {
                    bubbles[index].scale = 0.0
                    bubbles[index].opacity = 0.0
                }
            }
            else if progress >= bubbles[index].popThreshold {
                let popWindow = 0.05
                let popProgress = min(1.0, (progress - bubbles[index].popThreshold) / popWindow)

                withAnimation(.easeOut(duration: 0.3)) {
                    bubbles[index].scale = 1.0 - popProgress
                    bubbles[index].opacity = 1.0 - popProgress
                }
            }
        }
    }
}

struct BubbleItem: Identifiable {
    let id: Int
    var x: CGFloat
    var y: CGFloat
    let size: CGFloat
    let popThreshold: Double
    var scale: CGFloat
    var opacity: Double
}
