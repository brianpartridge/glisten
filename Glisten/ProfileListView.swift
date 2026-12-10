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

                if viewModel.rows.isEmpty {
                    emptyStateView
                } else {
                    profileListView
                }
            }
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
                }
            }
            .navigationDestination(for: UUID.self) { profileId in
                ProfilePagerView(viewModel: viewModel, initialProfileId: profileId)
            }
            .onAppear {
                viewModel.checkOnboardingCreate()
            }
            .task {
                await viewModel.task()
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

            Button {
                viewModel.state.activeSheet = .parentalGate
            } label: {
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
            ForEach(viewModel.rows) { row in
                ProfileRowView(row: row)
                    .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.rowTapped(row)
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    viewModel.state.activeSheet = .parentalGate
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add Brusher")
            }
        }
    }
}

struct ProfileRowView: View {
    let row: ProfileListViewModel.Row

    private var profile: Profile { row.profile }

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
                    if row.showsStreak {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(.orange)
                            .font(.subheadline)
                        Text("\(row.currentStreak)-day streak")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        Text("has brushed \(row.brushCount) times")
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

// `PreviewSeeds` is DEBUG only.
#if DEBUG
#Preview {
    @Previewable @State var viewModel = {
        // A preview uses an in-memory database. A failure must stop the preview.
        // swiftlint:disable:next force_try
        try! PreviewSeeds.emmaAndAda()
        return ProfileListViewModel(navigationStore: NavigationStore(), makePhotoService: { FakePhotoService() })
    }()
    ProfileListView(viewModel: viewModel)
}
#endif
