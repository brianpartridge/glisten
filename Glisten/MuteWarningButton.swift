//
//  MuteWarningButton.swift
//  Glisten
//

import SwiftUI
import GlistenCore

/// A yellow bar button that is in the toolbar only while the device is muted.
/// A tap opens a popover that says how to turn sound on.
struct MuteWarningToolbarItem: ToolbarContent {
    let viewModel: MuteWarningViewModel
    /// Puts a gap after the button, so it does not share a glass group with the next trailing item.
    var isFollowedBySpacer = false

    var body: some ToolbarContent {
        if viewModel.state.isIndicatorVisible {
            ToolbarItem(placement: .topBarTrailing) {
                MuteWarningButton(viewModel: viewModel)
            }
            if isFollowedBySpacer {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
        }
    }
}

struct MuteWarningButton: View {
    @Bindable var viewModel: MuteWarningViewModel

    var body: some View {
        Button {
            viewModel.buttonTapped()
        } label: {
            Image(systemName: viewModel.state.systemImage)
                .foregroundStyle(.yellow)
        }
        .accessibilityLabel(viewModel.state.accessibilityLabel)
        .accessibilityHint(viewModel.state.accessibilityHint)
        .popover(isPresented: $viewModel.isPopoverPresented) {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(viewModel.state.title)
                } icon: {
                    Image(systemName: viewModel.state.systemImage)
                        .foregroundStyle(.yellow)
                }
                .font(.headline)

                Text(viewModel.state.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            .frame(width: 300, alignment: .leading)
            .accessibilityElement(children: .combine)
            .presentationCompactAdaptation(.popover)
        }
    }
}

extension MuteWarningViewModel {
    fileprivate var isPopoverPresented: Bool {
        get { state.isPopoverPresented }
        set {
            if newValue {
                buttonTapped()
            } else {
                popoverDismissed()
            }
        }
    }
}
