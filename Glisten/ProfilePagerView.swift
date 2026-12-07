//
//  ProfilePagerView.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// Horizontally pages between every profile's detail screen so a parent can
/// switch kids without going back to the profile list.
struct ProfilePagerView: View {
    let viewModel: ProfileListViewModel
    @State private var selection: UUID
    @State private var detailViewModels: [UUID: ProfileDetailViewModel] = [:]
    @Environment(\.dismiss) private var dismiss

    init(viewModel: ProfileListViewModel, initialProfileId: UUID) {
        self.viewModel = viewModel
        _selection = State(initialValue: initialProfileId)
        var models: [UUID: ProfileDetailViewModel] = [:]
        for profile in viewModel.profiles {
            models[profile.id] = viewModel.makeProfileDetailViewModel(for: profile.id)
        }
        _detailViewModels = State(initialValue: models)
    }

    /// The fetch of `ProfileListViewModel.profiles`. After a create, the list loads the fetch
    /// again before it selects the new profile, so its page exists when the selection changes.
    private var profiles: [Profile] { viewModel.profiles }

    private var selectedTintColor: Color {
        (profiles.first { $0.id == selection }?.tintColor ?? .blue).color
    }

    var body: some View {
        ZStack {
            AmbientBackgroundView(accentColor: selectedTintColor)
                .animation(.easeInOut(duration: 0.35), value: selection)

            TabView(selection: $selection) {
                ForEach(profiles) { profile in
                    if let detailViewModel = detailViewModels[profile.id] {
                        ProfileDetailView(viewModel: detailViewModel, isEmbeddedInPager: true)
                            .tag(profile.id)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // Outside the pages: a destination inside a paged `TabView` can push for the wrong page.
            .brushingActivityDestination(detailViewModel: $detailViewModels[selection])
        }
        .navigationBarBackButtonHidden(true)
        .tint(selectedTintColor)
        .toolbar {
            ProfileDetailToolbarItems(
                muteWarningViewModel: viewModel.muteWarningViewModel,
                onShowProfiles: { dismiss() },
                onEdit: { detailViewModels[selection]?.state.activeSheet = .parentalGate }
            )
            if profiles.count > 1 {
                ToolbarItem(placement: .principal) {
                    pageIndicator
                }
            }
        }
        .onChange(of: selection) { _, newValue in
            viewModel.pageSelected(id: newValue)
            detailViewModels[newValue]?.pageSelected()
        }
        // Only the selected page sends its tip parameters, also after a change from iCloud sync.
        .onChange(of: detailViewModels[selection]?.state.tipParameters, initial: true) {
            detailViewModels[selection]?.tipParametersChanged()
        }
        .onChange(of: profiles.map(\.id)) { _, ids in
            syncDetailViewModels(with: ids)
        }
    }

    /// Adds a page for each new profile and removes the pages of deleted profiles.
    /// The debug menu can duplicate or import profiles while the pager is open.
    private func syncDetailViewModels(with ids: [UUID]) {
        for id in ids where detailViewModels[id] == nil {
            detailViewModels[id] = viewModel.makeProfileDetailViewModel(for: id)
        }
        for id in detailViewModels.keys where !ids.contains(id) {
            detailViewModels[id] = nil
        }
        if !ids.contains(selection) {
            if let first = ids.first {
                selection = first
            } else {
                dismiss()
            }
        }
    }

    private var pageIndicator: some View {
        HStack(spacing: 6) {
            ForEach(profiles) { profile in
                Circle()
                    .fill(profile.id == selection ? profile.tintColor.color : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Brusher")
        .accessibilityValue(pageIndicatorValue)
        // VoiceOver users swipe up or down on the dots to change the profile.
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selectAdjacentProfile(offset: 1)
            case .decrement: selectAdjacentProfile(offset: -1)
            @unknown default: break
            }
        }
    }

    private var pageIndicatorValue: String {
        guard let index = profiles.firstIndex(where: { $0.id == selection }) else { return "" }
        return "\(profiles[index].name), \(index + 1) of \(profiles.count)"
    }

    private func selectAdjacentProfile(offset: Int) {
        guard let index = profiles.firstIndex(where: { $0.id == selection }) else { return }
        let newIndex = index + offset
        guard profiles.indices.contains(newIndex) else { return }
        selection = profiles[newIndex].id
    }
}
