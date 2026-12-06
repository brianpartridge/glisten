//
//  RewardsShopView.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct RewardsShopView: View {
    @State var viewModel: RewardsShopViewModel

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackgroundView(accentColor: tintColor)

                List {
                    Section {
                        balanceHeader
                            .frame(maxWidth: .infinity)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    Section(header: Text("Items")) {
                        ForEach(viewModel.state.items) { item in
                            RewardItemRow(item: item, tintColor: tintColor) {
                                viewModel.itemTapped(item.item)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            }
            .navigationTitle("Rewards Shop")
            .navigationBarTitleDisplayMode(.inline)
            .tint(tintColor)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        viewModel.doneTapped()
                    }
                }
            }
            .confirmationDialog(
                viewModel.state.confirmation?.title ?? "",
                isPresented: Binding(
                    get: { viewModel.state.confirmation != nil },
                    set: { if !$0 { viewModel.cancelConfirmation() } }
                ),
                titleVisibility: .visible,
                presenting: viewModel.state.confirmation
            ) { confirmation in
                Button("Spend \(confirmation.cost) Tokens") {
                    viewModel.confirmPurchase()
                }
                Button("Cancel", role: .cancel) {
                    viewModel.cancelConfirmation()
                }
            } message: { confirmation in
                Text("\(confirmation.message) You'll have \(confirmation.balanceAfter) tokens left.")
            }
            .alert(
                viewModel.state.purchaseResult?.title ?? "",
                isPresented: Binding(
                    get: { viewModel.state.purchaseResult != nil },
                    set: { if !$0 { viewModel.purchaseResultDismissed() } }
                ),
                presenting: viewModel.state.purchaseResult
            ) { _ in
                Button("Awesome!") {
                    viewModel.purchaseResultDismissed()
                    viewModel.doneTapped()
                }
            } message: { result in
                Text(result.message)
            }
            .alert(
                "Oops",
                isPresented: Binding(
                    get: { viewModel.state.errorMessage != nil },
                    set: { if !$0 { viewModel.errorDismissed() } }
                ),
                presenting: viewModel.state.errorMessage
            ) { _ in
                Button("OK") {
                    viewModel.errorDismissed()
                }
            } message: { message in
                Text(message)
            }
        }
    }

    private var balanceHeader: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "circle.hexagongrid.fill")
                    .foregroundStyle(.yellow)
                    .font(.title)
                Text("\(viewModel.state.tokenBalance)")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundColor(tintColor)
            }
            Text("\(viewModel.state.profileName)'s Tokens")
                .font(.headline)
                .foregroundColor(.secondary)
        }
        .padding(.top, 16)
        .padding(.bottom, 8)
    }
}

private struct RewardItemRow: View {
    let item: RewardsShopViewModel.ViewState.ItemModel
    let tintColor: Color
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(item.isPurchasable ? tintColor : Color.gray, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.title)
                            .font(.headline)
                        Spacer()
                        HStack(spacing: 3) {
                            Image(systemName: "circle.hexagongrid.fill")
                                .foregroundStyle(.yellow)
                            Text("\(item.cost)")
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                    }

                    Text(item.description)
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    switch item.availability {
                    case .available(let summary):
                        Text(summary)
                            .font(.footnote)
                            .foregroundStyle(tintColor)
                    case .unavailable(let reason):
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(item.isPurchasable ? "Double tap to purchase" : "Not available")
    }
}

// `ProfileWrites.insertForPreview` is DEBUG only.
#if DEBUG
#Preview {
    @Previewable @State var preview: (manager: ProfileManager, profile: Profile) = {
        // swiftlint:disable:next force_try
        try! bootstrapGlisten()
        let manager = ProfileManager()
        let profile = Profile(name: "Emma", birthday: Date(), tintColor: .pink)
        ProfileWrites.insertForPreview(profile)
        return (manager, profile)
    }()
    RewardsShopView(
        viewModel: RewardsShopViewModel(profileManager: preview.manager, profileId: preview.profile.id)
    )
}
#endif
