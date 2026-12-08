//
//  LogViewerView.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set. The app log lines since this launch, newest first.
//

#if DEBUG_MENU
import SwiftUI
import GlistenCore

struct LogViewerView: View {
    let viewModel: LogViewerViewModel

    var body: some View {
        List {
            if let message = viewModel.state.errorMessage {
                Section {
                    Text(message)
                        .foregroundStyle(.red)
                }
            }
            Section {
                ForEach(viewModel.state.rows) { row in
                    LogLineView(entry: row.entry, state: viewModel.state)
                }
            } footer: {
                Text(footerText)
            }
        }
        .listStyle(.plain)
        .overlay {
            // A failed read shows its reason, not an empty result.
            if viewModel.state.rows.isEmpty, !viewModel.state.isLoading, viewModel.state.errorMessage == nil {
                ContentUnavailableView.search(text: viewModel.state.searchText)
            }
        }
        .searchable(text: Binding(
            get: { viewModel.state.searchText },
            set: { viewModel.searchTextChanged($0) }
        ))
        .refreshable {
            await viewModel.pulledToRefresh()
        }
        .task {
            await viewModel.task()
        }
        .navigationTitle("App Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                filterMenu
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    Task { await viewModel.refreshButtonTapped() }
                }
                .disabled(viewModel.state.isLoading)
            }
        }
    }

    private var footerText: String {
        var text = "\(viewModel.state.rows.count) of \(viewModel.state.entries.count) lines since launch."
        if viewModel.state.droppedCount > 0 {
            text += " \(viewModel.state.droppedCount) older lines are not shown."
        }
        return text
    }

    private var filterMenu: some View {
        Menu("Filter", systemImage: "line.3.horizontal.decrease.circle") {
            Picker("Category", selection: Binding(
                get: { viewModel.state.category },
                set: { viewModel.categorySelected($0) }
            )) {
                Text("All Categories").tag(String?.none)
                ForEach(viewModel.state.categories, id: \.self) { category in
                    Text(category).tag(String?.some(category))
                }
            }
            .pickerStyle(.menu)
            Picker("Level", selection: Binding(
                get: { viewModel.state.minimumLevel },
                set: { viewModel.minimumLevelSelected($0) }
            )) {
                ForEach(AppLogEntry.Level.allCases, id: \.self) { level in
                    Text(level == .debug ? "All Levels" : "\(level.title) and Up").tag(level)
                }
            }
            .pickerStyle(.menu)
            Picker("Time", selection: Binding(
                get: { viewModel.state.timeStyle },
                set: { viewModel.timeStyleSelected($0) }
            )) {
                ForEach(LogViewerViewModel.ViewState.TimeStyle.allCases, id: \.self) { style in
                    Text("\(style.rawValue) Time").tag(style)
                }
            }
            .pickerStyle(.menu)
        }
    }
}

private struct LogLineView: View {
    let entry: AppLogEntry
    let state: LogViewerViewModel.ViewState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                timeView
                Text(entry.level.title)
                    .foregroundStyle(levelColor)
                Text(entry.category)
                    .foregroundStyle(.secondary)
            }
            .font(.caption.monospaced())
            Text(entry.message)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
        }
    }

    /// Only a shown line with relative time updates each second. The list filters the lines
    /// one time for each change of the state, not for each update of a time text.
    @ViewBuilder private var timeView: some View {
        switch state.timeStyle {
        case .full:
            Text(state.timeText(for: entry, now: entry.date))
        case .relative:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(state.timeText(for: entry, now: context.date))
            }
        }
    }

    private var levelColor: Color {
        switch entry.level {
        case .debug, .info: .secondary
        case .notice: .blue
        case .error: .orange
        case .fault: .red
        }
    }
}
#endif
