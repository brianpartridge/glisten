//
//  WelcomeView.swift
//  Glisten
//

import SwiftUI

struct WelcomeView: View {
    @State private var currentPage = 0
    let onComplete: () -> Void

    private let pages: [WelcomePage] = [
        WelcomePage(
            symbolName: "sparkles",
            symbolColor: .blue,
            headline: "Make Brushing Fun",
            body: "The brusher reveals a favorite photo with every brush."
        ),
        WelcomePage(
            symbolName: "timer",
            symbolColor: .orange,
            headline: "Dentists Recommend 2 Minutes",
            body: "The American Dental Association recommends brushing for 2 minutes, morning and evening. Glisten makes every second count."
        ),
        WelcomePage(
            symbolName: "photo.on.rectangle.angled",
            symbolColor: .purple,
            headline: "Create a Photo Album",
            body: "Add photos of pets, characters, family, or anything they love to a Photos album. Glisten will reveal a new one each time."
        ),
        WelcomePage(
            symbolName: "person.crop.circle.badge.plus",
            symbolColor: .green,
            headline: "Create Your First Profile",
            body: "Set up a profile for each brusher. You control the settings \u{2014} they get the fun."
        ),
    ]

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TabView(selection: $currentPage) {
                ForEach(pages.indices, id: \.self) { index in
                    welcomePageView(pages[index], isLast: index == pages.count - 1)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button("Skip") {
                onComplete()
            }
            .font(.body)
            .foregroundStyle(.secondary)
            .padding(.trailing, 24)
            .padding(.top, 16)
        }
    }

    private func welcomePageView(_ page: WelcomePage, isLast: Bool) -> some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: page.symbolName)
                .font(.system(size: 80))
                .foregroundStyle(page.symbolColor)
                .padding(.bottom, 8)

            Text(page.headline)
                .font(.title)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)

            Text(page.body)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Spacer()

            if isLast {
                Button(action: {
                    onComplete()
                }) {
                    Text("Get Started")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.blue)
                        .cornerRadius(14)
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 60)
            } else {
                Color.clear.frame(height: 100)
            }
        }
    }
}

private struct WelcomePage {
    let symbolName: String
    let symbolColor: Color
    let headline: String
    let body: String
}

#Preview {
    WelcomeView(onComplete: {})
}
