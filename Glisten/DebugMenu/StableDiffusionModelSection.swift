//
//  StableDiffusionModelSection.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import SwiftUI
import GlistenCore

/// Downloads or removes the Stable Diffusion model that the SD image generator uses.
struct StableDiffusionModelSection: View {
    let downloader: StableDiffusionModelDownloader

    var body: some View {
        Section {
            switch downloader.status {
            case .notInstalled:
                LabeledContent("Model", value: "Not downloaded")
                Button("Download Model (\(StableDiffusionModel.sizeText(StableDiffusionModel.totalSize)))") {
                    downloader.startDownload()
                }
            case .downloading(let received, let total):
                ProgressView(value: Double(received), total: Double(max(total, 1))) {
                    Text("Downloading")
                } currentValueLabel: {
                    Text("\(StableDiffusionModel.sizeText(received)) of \(StableDiffusionModel.sizeText(total))")
                }
                Button("Cancel Download", role: .cancel) {
                    downloader.cancelDownload()
                }
            case .installed:
                LabeledContent("Model", value: "Downloaded")
                Button("Remove Model", role: .destructive) {
                    downloader.removeModel()
                }
            case .failed(let message):
                LabeledContent("Model", value: "Download failed")
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Try Again") {
                    downloader.startDownload()
                }
            }
        } header: {
            Text("Stable Diffusion Model")
        } footer: {
            Text("Apple's Stable Diffusion 1.5 model from Hugging Face. Use Wi-Fi, and keep the app open "
                + "until the download ends. The first generation after a download can take some minutes.")
        }
        .onChange(of: downloader.isDownloading, initial: true) { _, isDownloading in
            // The screen must not lock, because the download stops when the app goes to the background.
            UIApplication.shared.isIdleTimerDisabled = isDownloading
        }
    }
}
#endif
