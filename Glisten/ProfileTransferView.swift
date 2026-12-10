//
//  ProfileTransferView.swift
//  Glisten
//

import SwiftUI
import UniformTypeIdentifiers
import GlistenCore

// MARK: - View

struct ProfileTransferView: View {
    @State var viewModel: ProfileTransferViewModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let message = viewModel.state.resultMessage {
                    Text(message)
                        .font(.subheadline)
                        .foregroundColor(viewModel.state.isError ? .red : .green)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(viewModel.state.isError ? Color.red.opacity(0.1) : Color.green.opacity(0.1))
                        )
                        .padding(.horizontal)
                }

                if viewModel.state.isRestoring {
                    ProgressView("Restoring…")
                }

                Spacer()

                Button {
                    viewModel.backUpButtonTapped()
                } label: {
                    Label(viewModel.state.backUpButtonTitle, systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)
                .disabled(viewModel.state.isRestoring)

                Button {
                    viewModel.importButtonTapped()
                } label: {
                    Label(viewModel.state.importButtonTitle, systemImage: "square.and.arrow.down")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)
                .disabled(viewModel.state.isRestoring)

                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        viewModel.state.forceAllRowsTitle,
                        isOn: Binding(
                            get: { viewModel.state.forcesAllRows },
                            set: { viewModel.forceAllRowsToggled($0) }
                        )
                    )
                    Text(viewModel.state.forceAllRowsFooter)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .disabled(viewModel.state.isRestoring)

                Spacer()
            }
            .navigationTitle(viewModel.state.navigationTitle)
            // A restore must not lose its view model or its picked copy part way.
            .interactiveDismissDisabled(viewModel.state.isRestoring)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        viewModel.doneButtonTapped()
                    }
                    .disabled(viewModel.state.isRestoring)
                }
            }
            .fileExporter(
                isPresented: Binding(
                    get: { viewModel.state.activeDialog == .fileExporter },
                    set: { if !$0 { viewModel.state.activeDialog = nil } }
                ),
                document: viewModel.exportDocument,
                contentTypes: [.glistenBackup],
                defaultFilename: viewModel.exportFilename,
                onCompletion: { result in
                    viewModel.fileExported(result: result)
                },
                onCancellation: {
                    viewModel.exportCancelled()
                }
            )
            .fileImporter(
                isPresented: Binding(
                    get: { viewModel.state.activeDialog == .fileImporter },
                    set: { if !$0 { viewModel.state.activeDialog = nil } }
                ),
                allowedContentTypes: [.glistenBackup, .json]
            ) { result in
                viewModel.fileImported(result: result)
            }
            .alert(
                viewModel.state.importConfirmationTitle,
                isPresented: Binding(
                    get: { viewModel.state.activeDialog == .importConfirmation },
                    set: { if !$0 { viewModel.state.activeDialog = nil } }
                )
            ) {
                Button("Cancel", role: .cancel) {
                    viewModel.importCancelled()
                }
                Button("Replace", role: .destructive) {
                    Task { await viewModel.importConfirmed() }
                }
            } message: {
                Text(viewModel.state.importConfirmationMessage)
            }
        }
    }
}
