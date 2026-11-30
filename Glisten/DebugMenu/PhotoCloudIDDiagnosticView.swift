//
//  PhotoCloudIDDiagnosticView.swift
//  Glisten
//
//  TEMPORARY: spike for issue #96 (Photos cloud identifiers). Remove this file when the
//  design for #96 is chosen. See docs/spikes/96-photo-cloud-identifiers.md.
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import SwiftUI
import GlistenCore

struct PhotoCloudIDDiagnosticView: View {
    @State var viewModel: PhotoCloudIDDiagnosticViewModel

    var body: some View {
        List {
            Section {
                Picker("Test Case", selection: Binding(
                    get: { viewModel.state.testCaseID },
                    set: { viewModel.testCaseSelected($0) }
                )) {
                    Text("None").tag(String?.none)
                    ForEach(viewModel.state.testCases) { testCase in
                        Text("\(testCase.id) \(testCase.title)").tag(Optional(testCase.id))
                    }
                }
                Button("Copy Report") {
                    viewModel.copyReportButtonTapped()
                }
                .disabled(viewModel.state.report == nil || viewModel.state.isRunning)
                if let message = viewModel.state.statusMessage {
                    Text(message).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Pick the test case of docs/spikes/96-photo-cloud-identifiers.md, then copy the report.")
            }

            Section("Actions") {
                Button("Run Again") { Task { await viewModel.runButtonTapped() } }
                Button("List All Albums") { Task { await viewModel.listAllAlbumsButtonTapped() } }
                Button("Speed Test (\(PhotoCloudIDDiagnostic.speedTestLimit) Newest Photos)") {
                    Task { await viewModel.speedTestButtonTapped() }
                }
                if viewModel.state.isRunning {
                    ProgressView()
                }
            }
            .disabled(viewModel.state.isRunning)

            Section {
                TextField("Cloud IDs or a report", text: $viewModel.state.resolveInput, axis: .vertical)
                    .lineLimit(2...6)
                    .font(.caption.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Resolve Cloud IDs") { Task { await viewModel.resolveButtonTapped() } }
                    .disabled(viewModel.state.isRunning)
            } header: {
                Text("Resolve Cloud ID")
            } footer: {
                Text("Paste one cloud ID on each line, or a whole report from the other device.")
            }

            if let report = viewModel.state.report {
                Section("Status") {
                    LabeledContent("Device", value: report.device)
                    LabeledContent("Time", value: report.timestamp)
                    LabeledContent("Photo Access", value: report.authorization)
                    Text("iCloud Photos: \(report.iCloudPhotos)").font(.caption)
                }

                Section("Timing") {
                    ForEach(report.timings) { timing in
                        LabeledContent(timing.label, value: timing.text)
                    }
                }

                if let resolved = report.resolved {
                    Section("Resolved (\(resolved.count))") {
                        ForEach(resolved) { result in
                            DetailText(title: result.cloudID, lines: result.lines)
                        }
                    }
                }

                ForEach(report.profiles) { profile in
                    Section("Profile: \(profile.name)") {
                        if profile.items.isEmpty {
                            Text("No album and no event photos.").foregroundStyle(.secondary)
                        }
                        ForEach(profile.items) { item in
                            DetailText(title: item.label, lines: PhotoCloudIDDiagnostic.detailLines(for: item))
                        }
                    }
                }

                if let albums = report.albums {
                    Section("All Albums (\(albums.count))") {
                        ForEach(albums) { item in
                            DetailText(title: item.label, lines: PhotoCloudIDDiagnostic.detailLines(for: item))
                        }
                    }
                }
            }
        }
        .navigationTitle("Photo Cloud IDs")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.viewAppeared()
        }
    }
}

private struct DetailText: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.bold())
            Text(lines.joined(separator: "\n"))
                .font(.caption2.monospaced())
                .textSelection(.enabled)
        }
    }
}
#endif
