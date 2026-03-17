//
//  ParentalGateView.swift
//  Glisten
//

import SwiftUI

struct ParentalGateView: View {
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var challenge = ParentalGateCalculations.generateChallenge()
    @State private var answer = ""
    @State private var showError = false
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()

                VStack(spacing: 12) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)

                    Text("Grown-ups Only")
                        .font(.title2)
                        .fontWeight(.bold)

                    Text("Solve this to continue")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text(challenge.question)
                    .font(.system(size: 48, weight: .bold, design: .rounded))

                VStack(spacing: 8) {
                    TextField("Answer", text: $answer)
                        .keyboardType(.numberPad)
                        .font(.title)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                        .focused($isInputFocused)

                    if showError {
                        Text("Try again!")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Button {
                    if ParentalGateCalculations.validate(input: answer, challenge: challenge) {
                        dismiss()
                        onSuccess()
                    } else {
                        showError = true
                        answer = ""
                        challenge = ParentalGateCalculations.generateChallenge()
                    }
                } label: {
                    Text("Submit")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 160)
                        .padding(.vertical, 12)
                        .background(.blue, in: RoundedRectangle(cornerRadius: 10))
                }

                Spacer()
            }
            .frame(maxWidth: .infinity)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                isInputFocused = true
            }
        }
    }
}
