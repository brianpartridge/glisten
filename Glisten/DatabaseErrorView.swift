//
//  DatabaseErrorView.swift
//  Glisten
//

import SwiftUI

/// Shown in place of the app when the database cannot be opened or migrated at launch.
///
/// The data stays on the device. This screen does not offer to reset or delete it.
/// "Try Again" runs the bootstrap again. That is safe, because a failed bootstrap changes no data.
struct DatabaseErrorView: View {
    let errorDescription: String
    let onTryAgain: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 56))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                Text("Glisten Could Not Open Its Data")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)

                Text("Your brushing history and profiles are still on this device. Glisten did not delete them.")

                Text("Tap Try Again. If you see this screen again, check for an app update.")

                Button(action: onTryAgain) {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text("If the problem continues, contact support and include the details below.")

                VStack(alignment: .leading, spacing: 8) {
                    Text("Details for Support")
                        .font(.headline)
                    Text(errorDescription)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.secondary.opacity(0.12), in: .rect(cornerRadius: 12))
                    ShareLink(item: errorDescription) {
                        Label("Share Details", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .padding()
        }
    }
}

#Preview {
    DatabaseErrorView(
        errorDescription: """
            SQLite error 1: table brushingEvents has no column named isStreakKeeper \
            - while executing `INSERT INTO "brushingEvents" ...`
            """,
        onTryAgain: {}
    )
}
