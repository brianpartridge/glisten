//
//  ParallaxMotion.swift
//  Glisten
//

import GlistenCore
import SwiftUI
import UIKit

/// The one shared parallax tilt of the app.
///
/// `ParallaxMotionReader` writes the tilt. `AmbientBackgroundView` reads it inside its
/// `TimelineView`, one time for each frame. The tilt is not observed, so a new value
/// causes no view update. Only the timeline draws.
@MainActor
final class ParallaxTiltSource {
    var tilt: ParallaxTilt = .zero

    init() {}
}

extension EnvironmentValues {
    /// The shared tilt. With no source, the background gets no tilt. Previews need no setup.
    @Entry var parallaxTiltSource: ParallaxTiltSource?
}

/// Reports the viewer offset of the system motion effects as a `ParallaxTilt`.
///
/// It adds a `TiltReportingMotionEffect` to an invisible view. UIKit smooths the value, and
/// it stops motion effects with Reduce Motion and in Low Power Mode. So the app needs no
/// Core Motion, no usage key, and no permission prompt.
struct ParallaxMotionReader: UIViewRepresentable {
    let source: ParallaxTiltSource

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        // Not `isHidden`: UIKit can skip the motion effects of a hidden view.
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.addMotionEffect(TiltReportingMotionEffect { [weak source] offset in
            source?.tilt = ParallaxCalculations.tilt(
                viewerHorizontal: Double(offset.horizontal),
                viewerVertical: Double(offset.vertical)
            )
        })
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// A motion effect that changes no property. It only reports the viewer offset.
final class TiltReportingMotionEffect: UIMotionEffect {
    private let onViewerOffsetChange: @MainActor @Sendable (UIOffset) -> Void

    init(onViewerOffsetChange: @escaping @MainActor @Sendable (UIOffset) -> Void) {
        self.onViewerOffsetChange = onViewerOffsetChange
        super.init()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    // UIKit can copy a motion effect when it adds it to a view. The copy must report too.
    override func copy(with zone: NSZone? = nil) -> Any {
        TiltReportingMotionEffect(onViewerOffsetChange: onViewerOffsetChange)
    }

    override func keyPathsAndRelativeValues(forViewerOffset viewerOffset: UIOffset) -> [String: Any]? {
        // UIKit can call this on a background thread. Then send the value to the main queue.
        let report = onViewerOffsetChange
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                report(viewerOffset)
            }
        } else {
            DispatchQueue.main.async {
                report(viewerOffset)
            }
        }
        return [:]
    }
}
