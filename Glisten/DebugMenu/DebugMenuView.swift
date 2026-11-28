//
//  DebugMenuView.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set: in Debug builds, and in Release builds
//  when GLISTEN_DEBUG_MENU is set (see ci_scripts/ci_pre_xcodebuild.sh).
//

#if DEBUG_MENU
import SwiftUI
import GlistenCore

struct DebugMenuView: View {
    @State var viewModel: DebugMenuViewModel

    var body: some View {
        NavigationStack {
            List {
                if let message = viewModel.state.statusMessage {
                    Section {
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("App") {
                    LabeledContent("Version", value: viewModel.state.versionText)
                }

                Section {
                    Picker("Brush Duration", selection: Binding(
                        get: { viewModel.state.brushingDuration },
                        set: { viewModel.brushingDurationSelected($0) }
                    )) {
                        ForEach(viewModel.state.brushingDurationOptions, id: \.self) { duration in
                            Text(DebugMenuCalculations.durationChoiceText(duration)).tag(duration)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: {
                    Text("Brush Duration")
                } footer: {
                    Text("The next brush uses this duration. Default is "
                        + DebugMenuCalculations.durationText(viewModel.state.defaultBrushingDuration) + ".")
                }

                Section {
                    Picker("Brush Controls", selection: Binding(
                        get: { viewModel.state.brushingControlStyle },
                        set: { viewModel.brushingControlStyleSelected($0) }
                    )) {
                        ForEach(viewModel.state.brushingControlStyleOptions, id: \.self) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: {
                    Text("Brush Controls")
                } footer: {
                    Text("The next brush uses these controls. "
                        + "Floating is a round button that you can drag to a corner.")
                }

                Section {
                    Picker("Image Generator", selection: Binding(
                        get: { viewModel.state.imageGeneratorMode },
                        set: { viewModel.imageGeneratorModeSelected($0) }
                    )) {
                        ForEach(viewModel.state.imageGeneratorModeOptions, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: {
                    Text("Image Generator")
                } footer: {
                    Text("For profiles with Generated Images. Slow waits 5 seconds before the filter. "
                        + "Fail always fails. Hang never ends, so no image is made. "
                        + "SD uses Stable Diffusion. Download its model below first. "
                        + "A change removes the cached images.")
                }

                StableDiffusionModelSection(
                    downloader: .shared,
                    selection: viewModel.state.stableDiffusionModel,
                    onSelect: { viewModel.stableDiffusionModelSelected($0) }
                )

                Section("Data") {
                    NavigationLink("Storage") {
                        StorageView(downloader: .shared)
                    }
                    Button("Export and Import") {
                        viewModel.exportImportButtonTapped()
                    }
                }

                if !viewModel.state.profiles.isEmpty {
                    Section {
                        ForEach(viewModel.state.profiles) { profile in
                            NavigationLink("\(profile.name): Cached Images") {
                                CachedImagesView(viewModel: viewModel.makeCachedImagesViewModel(profileID: profile.id))
                            }
                            NavigationLink("\(profile.name): Filter Demo") {
                                FilterDemoView(viewModel: viewModel.makeFilterDemoViewModel(profileID: profile.id))
                            }
                            NavigationLink("\(profile.name): SD Tuning") {
                                StableDiffusionTuningView(
                                    viewModel: viewModel.makeStableDiffusionTuningViewModel(profileID: profile.id)
                                )
                            }
                        }
                    } header: {
                        Text("Generated Images")
                    } footer: {
                        Text("Cached Images shows the images that wait for the next brushes. "
                            + "Filter Demo applies each filter to photos from the profile's album. "
                            + "SD Tuning generates Stable Diffusion images from one album photo "
                            + "with settings that you change.")
                    }

                    Section {
                        ForEach(viewModel.state.profiles) { profile in
                            Button(profile.name) {
                                viewModel.duplicateProfileButtonTapped(id: profile.id)
                            }
                        }
                    } header: {
                        Text("Duplicate Profile")
                    } footer: {
                        Text("Copies the profile and its brushing events as \"<name> COPY\".")
                    }

                    Section {
                        ForEach(viewModel.state.profiles) { profile in
                            Button(profile.name) {
                                Task { await viewModel.testNotificationButtonTapped(id: profile.id) }
                            }
                        }
                    } header: {
                        Text("Test Notification")
                    } footer: {
                        Text("Asks for permission, then sends a reminder after 3 seconds.")
                    }
                }
            }
            .navigationTitle("Debug Menu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        viewModel.doneButtonTapped()
                    }
                }
            }
            .sheet(item: Binding(
                get: { viewModel.state.activeSheet },
                set: { newValue in
                    // A swipe down sets nil. Run the same cleanup as the Done button.
                    if newValue == nil {
                        viewModel.transferSheetDismissed()
                    } else {
                        viewModel.state.activeSheet = newValue
                    }
                }
            )) { sheet in
                switch sheet {
                case .transfer:
                    if let transferViewModel = viewModel.profileTransferViewModel {
                        ProfileTransferView(viewModel: transferViewModel)
                    }
                }
            }
        }
    }
}

#Preview {
    try! bootstrapGlisten()
    let profileManager = ProfileManager()
    profileManager.addProfile(Profile(name: "Ada", birthday: Date()))
    return DebugMenuView(viewModel: DebugMenuViewModel(
        profileManager: profileManager,
        navigationStore: NavigationStore(),
        appVersion: "1.0",
        buildNumber: "1",
        dismiss: {}
    ))
}
#endif
