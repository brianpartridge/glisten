//
//  StableDiffusionModelSection.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import SwiftUI
import GlistenCore
import UniformTypeIdentifiers

/// Selects the Stable Diffusion model that the SD image generator uses, and downloads or
/// removes each model.
struct StableDiffusionModelSection: View {
    let downloader: StableDiffusionModelDownloader
    let selection: StableDiffusionModel.Key
    let onSelect: (StableDiffusionModel.Key) -> Void
    /// The model to import. One file importer serves all rows, because SwiftUI does not
    /// show a file importer of a row when the next row has one too.
    /// SwiftUI sets `isImporting` to false before it calls the result handler, so the model
    /// to import is a separate value.
    @State private var importingID: StableDiffusionModel.Key?
    @State private var isImporting = false

    var body: some View {
        Section {
            Picker("Use", selection: Binding(get: { selection }, set: onSelect)) {
                ForEach(StableDiffusionModel.all) { model in
                    Text(model.title).tag(model.id)
                }
            }
            .pickerStyle(.menu)
            ForEach(StableDiffusionModel.all) { model in
                ModelRow(model: model, downloader: downloader) {
                    importingID = model.id
                    isImporting = true
                }
            }
        } header: {
            Text("Stable Diffusion Models")
        } footer: {
            Text("SD and SD Tuning use the selected model. A change removes the cached images. "
                + "Download only one model at a time, on Wi-Fi, and keep the app open until it ends. "
                + "For a 6-bit model, put the converted model folder in iCloud Drive, then import it. "
                + "The first generation after a download can take some minutes.")
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.folder]
        ) { result in
            if let id = importingID, case .success(let url) = result {
                downloader.startImport(id, from: url)
            }
            importingID = nil
        }
        .onChange(of: downloader.isDownloading, initial: true) { _, isDownloading in
            // The screen must not lock, because the download stops when the app goes to the background.
            UIApplication.shared.isIdleTimerDisabled = isDownloading
        }
    }
}

/// The status of one model, with its download or remove button.
private struct ModelRow: View {
    let model: StableDiffusionModel
    let downloader: StableDiffusionModelDownloader
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.title).font(.headline)
            Text(model.summary).font(.footnote).foregroundStyle(.secondary)
            switch downloader.status(of: model.id) {
            case .notInstalled:
                startButton(model.isImportedFromFiles
                    ? "Import from Files"
                    : "Download (about \(StableDiffusionModel.sizeText(model.approximateSize)))")
            case .downloading(let received, let total):
                ProgressView(value: Double(received), total: Double(max(total, 1))) {
                    Text("\(StableDiffusionModel.sizeText(received)) of \(StableDiffusionModel.sizeText(total))")
                        .font(.footnote)
                }
                Button("Cancel Download", role: .cancel) { downloader.cancelDownload() }
            case .installed:
                HStack {
                    Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button("Remove", role: .destructive) { downloader.removeModel(model.id) }
                }
            case .failed(let message):
                Text("Download failed: \(message)").font(.footnote).foregroundStyle(.red)
                startButton("Try Again")
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    /// Downloads the model, or opens Files to select the model folder to import.
    private func startButton(_ title: String) -> some View {
        Button(title) {
            if model.isImportedFromFiles {
                onImport()
            } else {
                downloader.startDownload(model.id)
            }
        }
        .disabled(downloader.isDownloading)
    }
}
#endif
