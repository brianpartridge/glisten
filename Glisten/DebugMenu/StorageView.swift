//
//  StorageView.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import GlistenCore
import SwiftUI

/// The disk space that the app uses, by folder, with a button that removes the caches, the
/// temporary files, and the model folders that are not installed.
struct StorageView: View {
    let downloader: StableDiffusionModelDownloader

    @State private var items: [StorageUsage.Item]?
    @State private var isRemoving = false
    @State private var isConfirming = false
    @State private var removedText: String?

    var body: some View {
        List {
            if let items {
                Section {
                    LabeledContent("All", value: StableDiffusionModel.sizeText(items.reduce(0) { $0 + $1.size }))
                    LabeledContent(
                        "Removable",
                        value: StableDiffusionModel.sizeText(items.filter(\.isRemovable).reduce(0) { $0 + $1.size })
                    )
                    Button("Remove Caches and Leftovers", role: .destructive) { isConfirming = true }
                        .disabled(isRemoving || downloader.isDownloading || !items.contains(where: \.isRemovable))
                } footer: {
                    Text((removedText.map { "Removed \($0). " } ?? "")
                        + "This removes the caches, the temporary files, and the model folders that are not installed. "
                        + "Core ML keeps a compiled copy of each model in the caches, also after you remove the model. "
                        + "The next generation compiles the model again, so it is slow. "
                        + "It does not remove installed models or cached images.")
                }
                Section("Folders") {
                    ForEach(items) { item in
                        LabeledContent {
                            Text(StableDiffusionModel.sizeText(item.size))
                        } label: {
                            Text(item.path).font(.footnote)
                            if item.isRemovable {
                                Text("Removable").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Storage")
        .confirmationDialog("Remove the caches and leftovers?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Task { await removeLeftovers() }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        items = await Task.detached(priority: .userInitiated) { StorageUsage.items() }.value
    }

    private func removeLeftovers() async {
        isRemoving = true
        defer { isRemoving = false }
        let removed = await Task.detached(priority: .userInitiated) { StorageUsage.removeLeftovers() }.value
        removedText = StableDiffusionModel.sizeText(removed)
        await load()
    }
}
#endif
