//
//  ProfileTransferView.swift
//  Glisten
//

import SwiftUI
import UniformTypeIdentifiers

// MARK: - FileDocument

struct GlistenBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - View

struct ProfileTransferView: View {
    struct ViewState: Equatable, Sendable {
        enum ActiveDialog: Equatable, Sendable {
            case fileExporter
            case fileImporter
            case importConfirmation
        }

        var activeDialog: ActiveDialog?
        var resultMessage: String?
        var isError = false
        var profileCount = 0
        var importProfileCount = 0
    }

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

                Spacer()

                Button {
                    viewModel.exportButtonTapped()
                } label: {
                    Label("Export \(viewModel.state.profileCount) Profiles", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)

                Button {
                    viewModel.importButtonTapped()
                } label: {
                    Label("Import Profiles", systemImage: "square.and.arrow.down")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)

                Spacer()
            }
            .navigationTitle("Transfer Profiles")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        viewModel.doneButtonTapped()
                    }
                }
            }
            .fileExporter(
                isPresented: Binding(
                    get: { viewModel.state.activeDialog == .fileExporter },
                    set: { if !$0 { viewModel.state.activeDialog = nil } }
                ),
                document: viewModel.exportDocument,
                contentType: .json,
                defaultFilename: viewModel.exportFilename
            ) { result in
                viewModel.fileExported(result: result)
            }
            .fileImporter(
                isPresented: Binding(
                    get: { viewModel.state.activeDialog == .fileImporter },
                    set: { if !$0 { viewModel.state.activeDialog = nil } }
                ),
                allowedContentTypes: [.json]
            ) { result in
                viewModel.fileImported(result: result)
            }
            .alert(
                "Replace All Profiles?",
                isPresented: Binding(
                    get: { viewModel.state.activeDialog == .importConfirmation },
                    set: { if !$0 { viewModel.state.activeDialog = nil } }
                )
            ) {
                Button("Cancel", role: .cancel) { }
                Button("Replace", role: .destructive) {
                    viewModel.importConfirmed()
                }
            } message: {
                Text("This will replace all existing profiles with \(viewModel.state.importProfileCount) imported profiles.")
            }
        }
    }
}
