//
//  StableDiffusionTuningViewModelTests.swift
//  GlistenTests
//

#if DEBUG_MENU
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

@Suite(.dependencies {
    $0.keyValueStore = FakeKeyValueStore()
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
})
@MainActor
struct StableDiffusionTuningViewModelTests {
    /// The settings of each generation.
    @MainActor final class Calls {
        var settings: [StableDiffusionSettings] = []
    }

    private let photo = Data("photo".utf8)

    private func makeViewModel(
        albumIdentifier: String? = "album",
        calls: Calls = Calls(),
        result: Result<Data, ImageGenerationError> = .success(Data("generated".utf8))
    ) -> StableDiffusionTuningViewModel {
        var photoService = FakePhotoService(imageData: photo)
        photoService.albumPhotoIdentifiers = ["a", "b"]
        return StableDiffusionTuningViewModel(
            profileName: "Emma",
            albumIdentifier: albumIdentifier,
            photoService: photoService,
            generate: { _, settings in
                calls.settings.append(settings)
                return StableDiffusionGenerator.Output(
                    imageData: try result.get(), seed: 42, photoDescription: "a dog",
                    prompt: "a dog, \(settings.prompt)", detail: "detail"
                )
            }
        )
    }

    @Test func appearLoadsAPhotoAndTheDefaults() async {
        let viewModel = makeViewModel()

        await viewModel.viewAppeared()

        #expect(viewModel.state.seedPhoto == photo)
        #expect(viewModel.state.settings == .defaults(for: .animation))
        #expect(viewModel.state.isSaved)
        #expect(viewModel.state.canGenerate)
    }

    @Test func profileWithoutAlbumShowsAMessage() async {
        let viewModel = makeViewModel(albumIdentifier: nil)

        await viewModel.viewAppeared()

        #expect(viewModel.state.message == "The profile has no album.")
        #expect(viewModel.state.canGenerate == false)
    }

    @Test func generateUsesTheChangedSettings() async {
        let calls = Calls()
        let viewModel = makeViewModel(calls: calls)
        await viewModel.viewAppeared()
        viewModel.state.settings.strength = 0.3

        viewModel.generateButtonTapped()
        #expect(viewModel.state.isGenerating)
        await Task.megaYield()

        #expect(calls.settings.map(\.strength) == [0.3])
        #expect(viewModel.state.result == Data("generated".utf8))
        #expect(viewModel.state.lastSeed == 42)
        #expect(viewModel.state.detail == "detail")
        #expect(viewModel.state.lastPrompt == "a dog, \(StableDiffusionSettings.defaults(for: .animation).prompt)")
        #expect(viewModel.state.isGenerating == false)
    }

    @Test func failedGenerationShowsTheReason() async {
        let viewModel = makeViewModel(result: .failure(.failed("No model.")))
        await viewModel.viewAppeared()

        viewModel.generateButtonTapped()
        await Task.megaYield()

        #expect(viewModel.state.message == "No model.")
        #expect(viewModel.state.result == nil)
    }

    @Test func fixedSeedUsesTheSeedOfTheLastResult() async {
        let viewModel = makeViewModel()
        await viewModel.viewAppeared()
        viewModel.generateButtonTapped()
        await Task.megaYield()

        viewModel.fixedSeedToggled(true)
        #expect(viewModel.state.settings.seed == 42)

        viewModel.fixedSeedToggled(false)
        #expect(viewModel.state.settings.seed == nil)
    }

    @Test func saveStoresTheSettingsForTheStyle() {
        let viewModel = makeViewModel()
        viewModel.styleSelected(.sketch)
        viewModel.state.settings.guidanceScale = 4
        #expect(viewModel.state.isSaved == false)

        viewModel.saveButtonTapped()

        #expect(viewModel.state.isSaved)
        #expect(StableDiffusionSettingsOverride().settings(for: .sketch).guidanceScale == 4)
        #expect(StableDiffusionSettingsOverride().value(for: .animation) == nil)
        #expect(makeViewModel().state.settings == .defaults(for: .animation))
    }

    @Test func styleChangeLoadsTheSavedSettingsOfThatStyle() {
        var saved = StableDiffusionSettings.defaults(for: .illustration)
        saved.prompt = "saved"
        StableDiffusionSettingsOverride().setValue(saved, for: .illustration)
        let viewModel = makeViewModel()

        viewModel.styleSelected(.illustration)

        #expect(viewModel.state.settings.prompt == "saved")
    }

    @Test func resetRemovesTheSavedSettings() {
        let viewModel = makeViewModel()
        viewModel.state.settings.prompt = "changed"
        viewModel.saveButtonTapped()

        viewModel.resetButtonTapped()

        #expect(StableDiffusionSettingsOverride().value(for: .animation) == nil)
        #expect(viewModel.state.settings == .defaults(for: .animation))
        #expect(viewModel.state.isDefault)
    }

    @Test func generatorUsesTheSavedSettings() {
        var saved = StableDiffusionSettings.defaults(for: .sketch)
        saved.strength = 0.25
        StableDiffusionSettingsOverride().setValue(saved, for: .sketch)

        #expect(StableDiffusionSettingsOverride().settings(for: .sketch).strength == 0.25)
        #expect(StableDiffusionSettingsOverride().settings(for: .animation) == .defaults(for: .animation))
    }

    @Test func effectiveStepsFollowTheStrength() {
        var settings = StableDiffusionSettings(prompt: "p", strength: 0.5, stepCount: 30)
        #expect(settings.effectiveStepCount == 15)
        settings.strength = 0.01
        #expect(settings.effectiveStepCount == 1)
    }
}
#endif
