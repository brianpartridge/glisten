//
//  RefreshSignal.swift
//  Glisten
//

import Dependencies
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Tells a screen that the day or the app state changed, so day-based state must refresh.
///
/// The live value merges `NSCalendarDayChanged`, `NSSystemClockDidChange`,
/// `NSSystemTimeZoneDidChange` and, on iOS, `UIApplication.didBecomeActiveNotification` and
/// `UIApplication.significantTimeChangeNotification`. The test value finishes at once, so a
/// test sends signals only when it overrides the dependency.
public struct RefreshSignal: Sendable {
    /// Returns a new stream. Each element means "refresh now".
    public var signals: @Sendable () -> AsyncStream<Void>

    public init(signals: @escaping @Sendable () -> AsyncStream<Void>) {
        self.signals = signals
    }
}

extension RefreshSignal: DependencyKey {
    public static var liveValue: RefreshSignal {
        RefreshSignal {
            notificationStream(names: liveNotificationNames)
        }
    }

    public static var testValue: RefreshSignal {
        RefreshSignal {
            AsyncStream { $0.finish() }
        }
    }

    public static var previewValue: RefreshSignal { testValue }

    static var liveNotificationNames: [Notification.Name] {
        var names: [Notification.Name] = [
            .NSCalendarDayChanged,
            .NSSystemClockDidChange,
            .NSSystemTimeZoneDidChange
        ]
        #if canImport(UIKit)
        names.append(UIApplication.didBecomeActiveNotification)
        names.append(UIApplication.significantTimeChangeNotification)
        #endif
        return names
    }

    /// A stream that yields one element for each posted notification with one of the names.
    /// The observers are removed when the stream ends.
    static func notificationStream(
        names: [Notification.Name],
        center: NotificationCenter = .default
    ) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observers = ObserverTokens(
                names.map { name in
                    center.addObserver(forName: name, object: nil, queue: nil) { _ in
                        continuation.yield()
                    }
                },
                center: center
            )
            continuation.onTermination = { _ in
                observers.removeAll()
            }
        }
    }
}

/// Holds the observer tokens so the termination handler can remove them.
private final class ObserverTokens: @unchecked Sendable {
    private let tokens: [any NSObjectProtocol]
    private let center: NotificationCenter

    init(_ tokens: [any NSObjectProtocol], center: NotificationCenter) {
        self.tokens = tokens
        self.center = center
    }

    func removeAll() {
        for token in tokens {
            center.removeObserver(token)
        }
    }
}

extension DependencyValues {
    public var refreshSignal: RefreshSignal {
        get { self[RefreshSignal.self] }
        set { self[RefreshSignal.self] = newValue }
    }
}
