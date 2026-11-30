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
                    ForEach(viewModel.state.syncRows) { row in
                        LabeledContent(row.label, value: row.value)
                    }
                    Button("Sync Now") {
                        Task { await viewModel.syncNowButtonTapped() }
                    }
                    .disabled(!viewModel.state.isSyncNowEnabled || viewModel.state.isSyncing)
                } header: {
                    Text("iCloud Sync")
                } footer: {
                    Text("Sends local changes, then fetches changes from iCloud.")
                }

                // TEMPORARY: issue #96 spike. Remove with PhotoCloudIDDiagnosticView.
                if let photoCloudIDViewModel = viewModel.photoCloudIDViewModel {
                    Section {
                        NavigationLink("Photo Cloud IDs") {
                            PhotoCloudIDDiagnosticView(viewModel: photoCloudIDViewModel)
                        }
                    } footer: {
                        Text("Issue #96 spike: converts the stored photo IDs to cloud IDs and back.")
                    }
                }

                Section("Data") {
                    Button("Export and Import") {
                        viewModel.exportImportButtonTapped()
                    }
                }

                if !viewModel.profiles.isEmpty {
                    Section {
                        ForEach(viewModel.profiles) { profile in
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
                        ForEach(viewModel.profiles) { profile in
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
            .task {
                await viewModel.viewAppeared()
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
