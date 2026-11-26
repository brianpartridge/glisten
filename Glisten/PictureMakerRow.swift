//
//  PictureMakerRow.swift
//  Glisten
//

import GlistenCore
import ImagePlayground
import SwiftUI

/// The Make a Picture rows on the profile edit screen. The button picks a seed photo and opens
/// Apple's Image Playground sheet with it. The picture that the parent picks goes to the cache
/// of the profile, for a later brush.
struct PictureMakerRow: View {
    @Bindable var viewModel: PictureMakerViewModel
    /// The style that the sheet selects first.
    let style: GeneratedImageStyle

    var body: some View {
        LabeledContent("Pictures Ready") {
            if let count = viewModel.state.cachedImageCount {
                Text("\(count) of \(viewModel.maximumCachedImages)")
            } else {
                ProgressView()
            }
        }
        .task { await viewModel.viewAppeared() }

        Button {
            Task { await viewModel.makePictureButtonTapped() }
        } label: {
            HStack {
                Label("Make a Picture", systemImage: "sparkles")
                if viewModel.state.isLoadingSeed {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(!viewModel.canMakePicture)
        .imagePlaygroundSheet(
            isPresented: $viewModel.state.isShowingPlayground,
            sourceImage: seedImage,
            onCompletion: { url in
                let data = try? Data(contentsOf: url)
                Task { await viewModel.pictureCreated(imageData: data) }
            },
            onCancellation: { viewModel.playgroundCancelled() }
        )
        .imagePlaygroundGenerationStyle(playgroundStyle)

        if let message = viewModel.state.message {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var seedImage: Image? {
        viewModel.state.seedImageData.flatMap(UIImage.init(data:)).map(Image.init(uiImage:))
    }

    private var playgroundStyle: ImagePlaygroundStyle {
        switch style {
        case .animation, .mix: .animation
        case .illustration: .illustration
        case .sketch: .sketch
        }
    }
}
