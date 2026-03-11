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
        var showingFileExporter = false
        var showingFileImporter = false
        var showingImportConfirmation = false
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
                isPresented: $viewModel.state.showingFileExporter,
                document: viewModel.exportDocument,
                contentType: .json,
                defaultFilename: viewModel.exportFilename
            ) { result in
                viewModel.fileExported(result: result)
            }
            .fileImporter(
                isPresented: $viewModel.state.showingFileImporter,
                allowedContentTypes: [.json]
            ) { result in
                viewModel.fileImported(result: result)
            }
            .alert(
                "Replace All Profiles?",
                isPresented: $viewModel.state.showingImportConfirmation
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
