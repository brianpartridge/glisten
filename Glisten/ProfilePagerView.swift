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

    init(viewModel: ProfileListViewModel, initialProfileId: UUID) {
        self.viewModel = viewModel
        _selection = State(initialValue: initialProfileId)
    }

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
                    ProfileDetailView(viewModel: detailViewModel(for: profile.id), showsBackground: false)
                        .tag(profile.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .toolbar {
            if profiles.count > 1 {
                ToolbarItem(placement: .principal) {
                    pageIndicator
                }
            }
        }
        .onChange(of: selection) { _, newValue in
            viewModel.pageSelected(id: newValue)
            detailViewModels[newValue]?.viewAppeared()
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
        .accessibilityLabel(pageIndicatorLabel)
    }

    private var pageIndicatorLabel: String {
        guard let index = profiles.firstIndex(where: { $0.id == selection }) else { return "" }
        return "Profile \(index + 1) of \(profiles.count). Swipe left or right to switch profiles."
    }

    private func detailViewModel(for profileId: UUID) -> ProfileDetailViewModel {
        if let existing = detailViewModels[profileId] {
            return existing
        }
        let created = viewModel.makeProfileDetailViewModel(for: profileId)
        detailViewModels[profileId] = created
        return created
    }
}
