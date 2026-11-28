//
//  StableDiffusionTuningView.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import GlistenCore
import SwiftUI

/// Generates Stable Diffusion images from one album photo with settings that you change.
struct StableDiffusionTuningView: View {
    @State var viewModel: StableDiffusionTuningViewModel
    @State private var enlargedImage: EnlargedImage?

    var body: some View {
        Form {
            imagesSection
            styleSection
            promptSection
            numbersSection
            saveSection
        }
        .navigationTitle("SD Tuning")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if viewModel.state.isLoadingPhoto {
                    ProgressView()
                } else {
                    Button("New Photo", systemImage: "shuffle") {
                        Task { await viewModel.newPhotoButtonTapped() }
                    }
                    .disabled(viewModel.state.isGenerating)
                }
            }
        }
        .sheet(item: $enlargedImage) { image in
            if let uiImage = UIImage(data: image.data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .presentationDetents([.large])
            }
        }
        .task { await viewModel.viewAppeared() }
        .onDisappear { viewModel.viewDisappeared() }
    }

    private var imagesSection: some View {
        Section {
            HStack(spacing: 8) {
                TuningImage(data: viewModel.state.seedPhoto, placeholder: "No photo")
                    .onTapGesture { enlarge(viewModel.state.seedPhoto) }
                TuningImage(
                    data: viewModel.state.result,
                    placeholder: viewModel.state.isGenerating ? nil : "Tap Generate"
                )
                .onTapGesture { enlarge(viewModel.state.result) }
            }
            if viewModel.state.isGenerating {
                Button("Cancel", role: .cancel) { viewModel.cancelButtonTapped() }
            } else {
                Button("Generate") { viewModel.generateButtonTapped() }
                    .disabled(!viewModel.state.canGenerate)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let message = viewModel.state.message {
                    Text(message).foregroundStyle(.red)
                }
                if let prompt = viewModel.state.lastPrompt {
                    Text("Prompt: \(prompt)")
                }
                if let detail = viewModel.state.detail {
                    Text(detail)
                }
                Text("Model: \(viewModel.state.modelTitle). Select the model in the debug menu. "
                    + "The model uses the center square of the photo. Tap an image to enlarge it.")
            }
        }
    }

    private var styleSection: some View {
        Section {
            Picker("Style", selection: Binding(
                get: { viewModel.state.style },
                set: { viewModel.styleSelected($0) }
            )) {
                ForEach(viewModel.state.styleOptions, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            Text("Style")
        } footer: {
            Text("A change loads the saved settings of the style.")
        }
    }

    private var promptSection: some View {
        Section {
            Toggle("Describe Photo", isOn: $viewModel.state.settings.describesPhoto)
            TextField("Prompt", text: $viewModel.state.settings.prompt, axis: .vertical)
                .lineLimit(2...6)
            TextField("Negative prompt", text: $viewModel.state.settings.negativePrompt, axis: .vertical)
                .lineLimit(2...6)
                .foregroundStyle(.secondary)
        } header: {
            Text("Prompt and Negative Prompt")
        } footer: {
            Text("Describe Photo: Apple Intelligence describes the photo on the device, and the description "
                + "goes in front of the prompt. Use style words only in the prompt. Words for objects, such as "
                + "\"characters\", add new things to the photo. The negative prompt lists what the image must not "
                + "have.")
        }
    }

    private var numbersSection: some View {
        Section {
            SettingSlider(
                title: "Strength", value: $viewModel.state.settings.strength,
                range: 0.1...0.9, step: 0.05, format: "%.2f"
            )
            SettingSlider(
                title: "Guidance", value: $viewModel.state.settings.guidanceScale,
                range: 1...12, step: 0.5, format: "%.1f"
            )
            Stepper(
                "Steps: \(viewModel.state.settings.stepCount) (runs \(viewModel.state.settings.effectiveStepCount))",
                value: $viewModel.state.settings.stepCount, in: 10...60, step: 5
            )
            Toggle("Fixed Seed", isOn: Binding(
                get: { viewModel.state.settings.seed != nil },
                set: { viewModel.fixedSeedToggled($0) }
            ))
            if let seed = viewModel.state.settings.seed {
                LabeledContent("Seed", value: String(seed))
            }
        } footer: {
            Text("Strength: low keeps more of the photo, high gives more style and more strange shapes. "
                + "Guidance: how strongly the image follows the prompt. "
                + "Steps: more steps give cleaner details and take more time. "
                + "Fixed Seed: the same settings give the same image, so only your change shows.")
        }
    }

    private var saveSection: some View {
        Section {
            Button("Save for \(viewModel.state.style.title) Brushes") { viewModel.saveButtonTapped() }
                .disabled(viewModel.state.isSaved)
            Button("Reset to Defaults", role: .destructive) { viewModel.resetButtonTapped() }
                .disabled(viewModel.state.isDefault && viewModel.state.isSaved)
        } footer: {
            Text("Brushes of all profiles use the saved settings of the style when the image generator is SD. "
                + "Do not generate here while a brush prepares an image, because two generations can use "
                + "too much memory.")
        }
    }

    private func enlarge(_ data: Data?) {
        if let data { enlargedImage = EnlargedImage(data: data) }
    }
}

private struct EnlargedImage: Identifiable {
    let id = UUID()
    let data: Data
}

/// A square image. A nil placeholder shows a spinner while there is no image.
private struct TuningImage: View {
    let data: Data?
    let placeholder: String?

    var body: some View {
        Color.secondary.opacity(0.15)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = data.flatMap(UIImage.init(data:)) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if let placeholder {
                    Text(placeholder)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .clipShape(.rect(cornerRadius: 8))
    }
}

/// A slider with its title and value.
private struct SettingSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let format: String

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(title, value: String(format: format, value))
            Slider(value: $value, in: range, step: step)
        }
    }
}
#endif
