//
//  GeneratedImageDebugSection.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import GlistenCore
import SwiftUI

/// The generated images tools in the Debug section of the profile edit screen: the cache
/// count, the step of a running preparation, a Generate Now button, and the recent log.
struct GeneratedImageDebugSection: View {
    let viewModel: GeneratedImageDebugViewModel

    /// The most log entries that the section shows.
    private static let visibleLogEntries = 15

    var body: some View {
        Section {
            LabeledContent("Cached Images") {
                if let count = viewModel.state.cachedImageCount {
                    Text("\(count) of \(viewModel.maximumCachedImages)")
                } else {
                    ProgressView()
                }
            }

            if let progress = viewModel.progress {
                ProgressRow(progress: progress)
            }

            Button("Generate Now") {
                Task { await viewModel.generateNowButtonTapped() }
            }
            .disabled(viewModel.progress != nil)

            Button("Clear Cached Images") {
                Task { await viewModel.clearCacheButtonTapped() }
            }
        } header: {
            Text("Generated Images")
        } footer: {
            Text(viewModel.state.message
                ?? "Generate Now uses the saved profile. Saved pictures stay in Photos.")
        }
        .task { await viewModel.viewAppeared() }

        Section {
            if viewModel.logEntries.isEmpty {
                Text("No events yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(viewModel.logEntries.prefix(Self.visibleLogEntries)) { entry in
                LogRow(entry: entry)
            }
            if !viewModel.logEntries.isEmpty {
                Button("Clear Log", role: .destructive) {
                    viewModel.clearLogButtonTapped()
                }
            }
        } header: {
            Text("Generation Log")
        }
    }
}

/// The step and the elapsed time of a running preparation.
private struct ProgressRow: View {
    let progress: PreparationProgress

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text(progress.phase.rawValue)
                Text(progress.style.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            TimelineView(.periodic(from: progress.start, by: 1)) { context in
                Text("\(Int(context.date.timeIntervalSince(progress.start))) s")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// One log entry: an icon for the outcome, the time, the duration, and the detail.
private struct LogRow: View {
    let entry: GenerationLogEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(entry.outcome.rawValue.capitalized)
                        .fontWeight(.semibold)
                    Spacer()
                    Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute().second())
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                Text(entry.detail)
                    .font(.caption)
                    .textSelection(.enabled)
                if let duration = entry.duration {
                    Text(String(format: "%.1f s", duration))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var icon: String {
        switch entry.outcome {
        case .generated: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .skipped: "minus.circle.fill"
        case .used: "photo.fill"
        case .missed: "questionmark.circle.fill"
        }
    }

    private var color: Color {
        switch entry.outcome {
        case .generated, .used: .green
        case .failed: .red
        case .skipped, .missed: .orange
        }
    }
}
#endif
