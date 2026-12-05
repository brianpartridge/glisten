//
//  ParentalGateView.swift
//  Glisten
//

import SwiftUI
import GlistenCore

struct ParentalGateView: View {
    var tintColor: Color = .blue
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var challenge = ParentalGateCalculations.generateChallenge()
    @State private var answer = ""
    @State private var showError = false
    @State private var shakeOffset: CGFloat = 0
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()

                VStack(spacing: 12) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Text("Grown-ups Only")
                        .font(.title2)
                        .fontWeight(.bold)

                    Text("Solve this to continue")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text(challenge.question)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .offset(x: shakeOffset)
                    // VoiceOver does not always speak "÷" as "divided by".
                    .accessibilityLabel(
                        "What is \(challenge.question.replacingOccurrences(of: "÷", with: "divided by"))?"
                    )

                VStack(spacing: 8) {
                    TextField("Answer", text: $answer)
                        .keyboardType(.numberPad)
                        .font(.title)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                        .focused($isInputFocused)

                    Text("Try again!")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .opacity(showError ? 1 : 0)
                }

                Button {
                    if ParentalGateCalculations.validate(input: answer, challenge: challenge) {
                        dismiss()
                        onSuccess()
                    } else {
                        showError = true
                        answer = ""
                        challenge = ParentalGateCalculations.generateChallenge()
                        withAnimation(.default) {
                            shakeOffset = 12
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            withAnimation(.default) { shakeOffset = -10 }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                            withAnimation(.default) { shakeOffset = 8 }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                            withAnimation(.default) { shakeOffset = -6 }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                            withAnimation(.default) { shakeOffset = 0 }
                        }
                    }
                } label: {
                    Text("Submit")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 160)
                        .padding(.vertical, 12)
                        .background(answer.isEmpty ? Color.gray : tintColor, in: RoundedRectangle(cornerRadius: 10))
                }
                .disabled(answer.isEmpty)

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
