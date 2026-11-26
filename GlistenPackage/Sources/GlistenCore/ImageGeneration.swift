//
//  ImageGeneration.swift
//  Glisten
//

import Clocks
import Foundation

// MARK: - Seed photo

enum SeedPhotoSelection {
    /// The width and height for which a photo loads. The photo keeps its aspect ratio.
    static let seedSize = 800.0

    /// A random album photo by the usual rules: prefer a photo the profile has never seen, and
    /// avoid recent photos. It is never a generated image that a brush saved.
    @MainActor
    static func photoIdentifier(
        from albumIdentifier: String,
        events: [BrushingEvent],
        photoService: any PhotoService
    ) -> String? {
        let recent = events
            .sorted(by: { $0.timestamp < $1.timestamp })
            .compactMap(\.photoLocalIdentifier)
        let viewed = Set(events.compactMap(\.photoLocalIdentifier))
        let generated = events.compactMap(\.generatedPhotoLocalIdentifier)
        return photoService.getRandomPhotoIdentifier(
            from: albumIdentifier,
            viewedIdentifiers: Array(viewed),
            recentlyUsedIdentifiers: recent,
            excludedIdentifiers: generated
        )
    }
}

// MARK: - Timeouts

@MainActor
enum ImageGeneration {
    /// Why a generation made no image.
    struct Failure: Error, Equatable {
        let description: String
    }

    /// Returns a generated image, or the reason for a failure or a timeout. At the timeout the
    /// generation is cancelled.
    static func generate(
        from seed: Data,
        style: GeneratedImageStyle,
        generator: any ImageGenerator,
        clock: any Clock<Duration>,
        timeout: Duration
    ) async -> Result<Data, Failure> {
        let generation = Task { () -> Result<Data, Failure>? in
            do {
                return .success(try await generator.generateImage(from: seed, style: style))
            } catch {
                return .failure(Failure(description: describe(error)))
            }
        }
        guard let result = await value(of: generation, timeout: timeout, clock: clock) else {
            generation.cancel()
            return .failure(Failure(description: "No image after \(timeout.components.seconds) seconds."))
        }
        return result
    }

    /// A description of a generator error that names the error and its message.
    static func describe(_ error: any Error) -> String {
        if let error = error as? ImageGenerationError {
            return error.description
        }
        let message = error.localizedDescription
        return "\(type(of: error)).\(error): \(message)"
    }

    /// The value of `task`, or nil when the task takes longer than `timeout`. It does not
    /// cancel the task, so the task can still finish its work.
    static func value<Value: Sendable>(
        of task: Task<Value?, Never>,
        timeout: Duration,
        clock: any Clock<Duration>
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            let resume = ResumeOnce(continuation)
            let timer = Task {
                guard (try? await clock.sleep(for: timeout)) != nil else { return }
                resume(nil)
            }
            Task {
                let value = await task.value
                timer.cancel()
                resume(value)
            }
        }
    }

    /// Resumes a continuation with the first value only.
    private final class ResumeOnce<Value: Sendable> {
        private var continuation: CheckedContinuation<Value?, Never>?

        init(_ continuation: CheckedContinuation<Value?, Never>) {
            self.continuation = continuation
        }

        func callAsFunction(_ value: Value?) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}
