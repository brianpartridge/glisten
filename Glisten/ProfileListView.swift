//
//  ProfileListView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import GlistenCore

struct ProfileListView: View {
    @State var viewModel: ProfileListViewModel

    private var navigationPath: Binding<[UUID]> {
        Binding(
            get: {
                viewModel.navigationStore.selectedProfileId.map { [$0] } ?? []
            },
            set: { newPath in
                viewModel.navigationStore.selectedProfileId = newPath.last
            }
        )
    }

    var body: some View {
        NavigationStack(path: navigationPath) {
            ZStack {
                AmbientBackgroundView(accentColor: nil)

                if viewModel.profiles.isEmpty {
                    emptyStateView
                } else {
                    profileListView
                }
            }
            #if DEBUG
            .onTapGesture(count: 3) {
                viewModel.transferButtonTapped()
            }
            #endif
            .navigationTitle("Brushers")
            .sheet(item: Binding(
                get: { viewModel.state.activeSheet },
                set: { viewModel.state.activeSheet = $0 }
            )) { sheet in
                switch sheet {
                case .parentalGate:
                    ParentalGateView {
                        viewModel.addProfileButtonTapped()
                    }
                case .createProfile:
                    if let creationVM = viewModel.profileCreationViewModel {
                        ProfileCreationView(viewModel: creationVM)
                    }
                case .transfer:
                    if let transferVM = viewModel.profileTransferViewModel {
                        ProfileTransferView(viewModel: transferVM)
                    }
                }
            }
            .navigationDestination(for: UUID.self) { profileId in
                ProfilePagerView(viewModel: viewModel, initialProfileId: profileId)
            }
            .onChange(of: viewModel.navigationStore.selectedProfileId) { _, newValue in
                if newValue == nil {
                    viewModel.refreshProfiles()
                }
            }
            .onAppear {
                viewModel.checkOnboardingCreate()
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 24) {
            Image(systemName: "person.circle")
                .font(.system(size: 80))
                .foregroundColor(.blue)

            Text("No Profiles Yet")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Create your first profile to start tracking brushing habits")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button(action: {
                viewModel.state.activeSheet = .parentalGate
            }) {
                Label("Create First Profile", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.blue)
                    .cornerRadius(10)
            }
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
        .padding(.horizontal, 24)
    }

    private var profileListView: some View {
        List {
            ForEach(viewModel.profiles) { profile in
                ProfileRowView(profile: profile, events: viewModel.profileManager.events(for: profile.id))
                    .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
                    .contentShape(Rectangle())
                    #if targetEnvironment(simulator)
                    .onTapGesture(count: 3) {
                        viewModel.duplicateProfile(profile)
                    }
                    #endif
                    .onTapGesture {
                        viewModel.profileSelected(profile)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    viewModel.state.activeSheet = .parentalGate
                }) {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

struct ProfileRowView: View {
    let profile: Profile
    let events: [BrushingEvent]

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                if let avatarImage = profile.avatarImage {
                    Image(uiImage: avatarImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 60, height: 60)
                        .foregroundColor(profile.tintColor.color)
                }

                Circle()
                    .stroke(profile.tintColor.color, lineWidth: 3)
                    .frame(width: 66, height: 66)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(profile.name)
                    .font(.headline)

                HStack(spacing: 4) {
                    let streak = StreakCalculations.currentStreak(
                        from: events, referenceDate: Date(), calendar: .current
                    )
                    if streak > 1 {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                        Text("\(streak)-day streak")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        Text("has brushed \(events.count) times")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .foregroundColor(.secondary)
                .font(.caption)
        }
        .padding(.vertical, 8)
    }
}

#Preview {
    // swiftlint:disable:next force_try
    @Previewable @State var manager = { try! bootstrapGlisten(); return ProfileManager() }()
    ProfileListView(viewModel: ProfileListViewModel(
        profileManager: manager,
        navigationStore: NavigationStore(),
        makePhotoService: { FakePhotoService() }
    ))
}
