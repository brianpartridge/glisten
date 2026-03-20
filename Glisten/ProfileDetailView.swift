//
//  ProfileDetailView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import TipKit

struct ProfileDetailView: View {
    struct ViewState: Equatable, Sendable {
        var profileName: String = ""
        var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        var avatarImageData: Data?
        var brushingEventCount: Int = 0
        var isBirthday: Bool = false
        var isMuted: Bool = false
        var showConfetti: Bool = false
        var hasShownBirthdayConfetti: Bool = false
        var shouldLoadThumbnails: Bool = false
        var navigateToBrushingActivity: Bool = false
        enum ActiveSheet: Equatable, Sendable, Identifiable {
            case parentalGate
            case editProfile

            var id: Self { self }
        }

        var activeSheet: ActiveSheet?
        var fullscreenPhotoIdentifier: String?
        var profileWasDeleted: Bool = false
        var hasMoreBrushingEvents: Bool = false
        var todayBrushCount: Int = 0
        var currentStreak: Int = 0
        var streakMilestoneMessage: String?
        var showStreakMilestone: Bool = false
    }

    @State var viewModel: ProfileDetailViewModel
    @Environment(\.dismiss) private var dismiss

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    private var avatarImage: UIImage? {
        guard let data = viewModel.state.avatarImageData else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 32) {
                    profileAvatarSection
                    startBrushingButton
                    streakPanel
                    messagePanel
                    recentActivitySection
                    Spacer()
                }
            }

            if viewModel.state.showConfetti {
                BirthdayConfettiView()
                    .allowsHitTesting(false)
            }

            if viewModel.state.showStreakMilestone, let message = viewModel.state.streakMilestoneMessage {
                streakMilestoneOverlay(message: message)
            }
        }
        #if targetEnvironment(simulator)
        .onTapGesture(count: 3) {
            viewModel.scheduleTestNotification()
        }
        #endif
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .tint(tintColor)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "person.2.fill")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    viewModel.state.activeSheet = .parentalGate
                } label: {
                    Image(systemName: "pencil")
                }
            }
        }
        .sheet(item: Binding(
            get: { viewModel.state.activeSheet },
            set: { viewModel.state.activeSheet = $0 }
        )) { sheet in
            switch sheet {
            case .parentalGate:
                ParentalGateView(tintColor: tintColor) {
                    viewModel.editButtonTapped()
                }
            case .editProfile:
                if let editVM = viewModel.editProfileViewModel {
                    ProfileCreationView(viewModel: editVM)
                }
            }
        }
        .fullScreenCover(item: Binding(
            get: { viewModel.state.fullscreenPhotoIdentifier.map { PhotoIdentifierWrapper(id: $0) } },
            set: { newValue in
                if newValue == nil {
                    viewModel.fullscreenPhotoDismissed()
                }
            }
        )) { wrapper in
            FullscreenPhotoView(photoIdentifier: wrapper.id)
        }
        .onAppear {
            viewModel.viewAppeared()
        }
        .task {
            guard viewModel.state.isBirthday && !viewModel.state.hasShownBirthdayConfetti else { return }
            viewModel.birthdayConfettiShown()
            viewModel.state.showConfetti = true
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            viewModel.confettiFinished()
        }
        .onChange(of: viewModel.state.showStreakMilestone) { _, show in
            if show {
                Task {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    withAnimation {
                        viewModel.state.showStreakMilestone = false
                        viewModel.state.streakMilestoneMessage = nil
                    }
                }
            }
        }
    }

    private func streakMilestoneOverlay(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "flame.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)

            Text(message)
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 32)
        .transition(.scale.combined(with: .opacity))
        .allowsHitTesting(false)
    }

    // MARK: - Subviews

    @ViewBuilder
    private var streakPanel: some View {
        if viewModel.state.brushingEventCount > 0 {
            VStack(spacing: 16) {
                todayProgressView
                if viewModel.state.currentStreak > 0 {
                    Divider()
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(viewModel.state.currentStreak >= 7 ? .orange : tintColor)
                        Text("\(viewModel.state.currentStreak)")
                            .font(.title)
                            .fontWeight(.bold)
                        Text(viewModel.state.currentStreak == 1 ? "day streak" : "day streak")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 32)
        }
    }

    private var todayProgressView: some View {
        let count = viewModel.state.todayBrushCount
        let goal = StreakCalculations.dailyGoal
        let isComplete = count >= goal
        return HStack(spacing: 8) {
            Text("Today")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            ForEach(0..<goal, id: \.self) { index in
                Image(systemName: index < count ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(index < count ? .green : .secondary.opacity(0.4))
            }
            if isComplete {
                Text("Complete!")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.green)
            }
        }
    }

    @ViewBuilder
    private var messagePanel: some View {
        if viewModel.state.isBirthday {
            Label("Happy Birthday, \(viewModel.state.profileName)!", systemImage: "birthday.cake")
                .font(.headline)
                .foregroundStyle(.green)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 32)
        }
        if viewModel.state.isMuted {
            Label("Your device is muted", systemImage: "speaker.slash.fill")
                .font(.headline)
                .foregroundStyle(.yellow)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 32)
        }
    }

    private var profileAvatarSection: some View {
        VStack(spacing: 16) {
            ZStack {
                if let avatarImage {
                    Image(uiImage: avatarImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 120, height: 120)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 120, height: 120)
                        .foregroundColor(tintColor)
                }

                Circle()
                    .stroke(tintColor, lineWidth: 4)
                    .frame(width: 128, height: 128)
            }

            Text(viewModel.state.profileName)
                .font(.title)
                .fontWeight(.bold)
        }
        .padding(.top, 24)
    }

    private var startBrushingButton: some View {
        let startBrushingTip = StartBrushingTip()
        let addMorePhotosTip = AddMorePhotosTip()
        let setUpRemindersTip = SetUpRemindersTip()

        return VStack(spacing: 12) {
            if let profile = viewModel.currentProfile() {
                NavigationLink(destination: BrushingActivityView(
                    viewModel: BrushingActivityViewModel(
                        profileManager: viewModel.profileManager,
                        profile: profile,
                        photoService: viewModel.photoService,
                        dismiss: { viewModel.state.navigateToBrushingActivity = false },
                        onBrushingCompleted: {
                            viewModel.brushingCompleted()
                        }
                    )
                ), isActive: $viewModel.state.navigateToBrushingActivity) {
                    EmptyView()
                }
                .hidden()
            }

            TipView(startBrushingTip)
                .padding(.horizontal, 32)

            Button(action: {
                viewModel.state.navigateToBrushingActivity = true
            }) {
                Text("Start Brushing")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(tintColor)
                    .cornerRadius(16)
            }
            .padding(.horizontal, 32)

            TipView(addMorePhotosTip)
                .padding(.horizontal, 32)

            TipView(setUpRemindersTip)
                .padding(.horizontal, 32)
        }
    }

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !viewModel.recentBrushingEvents.isEmpty {
                recentActivityHeader
                recentEventsList
            }
        }
    }

    private var recentActivityHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Recent Activity")
                .font(.title2)
                .fontWeight(.semibold)

            Spacer()

            if viewModel.hasMoreBrushingEvents, let historyVM = viewModel.makeBrushingHistoryViewModel() {
                NavigationLink(destination: BrushingHistoryView(viewModel: historyVM)) {
                    Text("View All")
                        .font(.body)
                        .foregroundColor(tintColor)
                }
            }
        }
        .padding(.horizontal, 32)
    }

    private var recentEventsList: some View {
        LazyVStack(spacing: 0) {
            ForEach(viewModel.recentBrushingEvents) { event in
                BrushingEventRow(
                    event: event,
                    photoService: viewModel.photoService,
                    onPhotoTapped: { identifier in
                        viewModel.photoTapped(identifier: identifier)
                    },
                    shouldLoadThumbnail: viewModel.state.shouldLoadThumbnails
                )

                if event.id != viewModel.recentBrushingEvents.last?.id {
                    Divider()
                        .padding(.leading, 92)
                }
            }
        }
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .padding(.horizontal, 16)
    }
}

// MARK: - Photo Identifier Wrapper

struct PhotoIdentifierWrapper: Identifiable {
    let id: String
}

// MARK: - Brushing Event Row

struct BrushingEventRow: View {
    let event: BrushingEvent
    let photoService: PhotoService
    let onPhotoTapped: ((String) -> Void)?
    let shouldLoadThumbnail: Bool

    @State private var thumbnailImage: UIImage?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private var formattedDate: String {
        Self.dateFormatter.string(from: event.timestamp)
    }

    var body: some View {
        HStack(spacing: 16) {
            if let identifier = event.photoLocalIdentifier {
                Group {
                    if let thumbnail = thumbnailImage {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .overlay(
                                ProgressView()
                            )
                    }
                }
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 60))
                    .foregroundColor(.green)
                    .frame(width: 60, height: 60)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Brushed")
                    .font(.headline)

                Text(formattedDate)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if event.photoLocalIdentifier != nil {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture {
            if let identifier = event.photoLocalIdentifier {
                onPhotoTapped?(identifier)
            }
        }
        .task(id: shouldLoadThumbnail) {
            if shouldLoadThumbnail, let identifier = event.photoLocalIdentifier {
                await loadThumbnail(identifier: identifier)
            }
        }
    }

    private func loadThumbnail(identifier: String) async {
        _ = await photoService.requestAuthorization()
        thumbnailImage = await photoService.loadThumbnail(for: identifier)
    }
}

// MARK: - Birthday Confetti View

struct BirthdayConfettiPiece: Identifiable {
    let id: Int
    let emoji: String
    var x: CGFloat
    var y: CGFloat
    let size: CGFloat
    var rotation: Double
    var opacity: Double
}

struct BirthdayConfettiView: View {
    @State private var pieces: [BirthdayConfettiPiece] = []

    private let emojis = ["🎉", "🎂", "🎈", "🎁", "✨", "⭐️", "🥳", "🎊"]

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ForEach(pieces) { piece in
                    Text(piece.emoji)
                        .font(.system(size: piece.size))
                        .position(x: piece.x, y: piece.y)
                        .rotationEffect(.degrees(piece.rotation))
                        .opacity(piece.opacity)
                }
            }
            .task {
                await MainActor.run {
                    generateConfetti(in: geometry.size)
                }
            }
        }
        .ignoresSafeArea()
    }

    private func generateConfetti(in size: CGSize) {
        pieces = (0..<50).map { i in
            BirthdayConfettiPiece(
                id: i,
                emoji: emojis.randomElement() ?? "🎉",
                x: CGFloat.random(in: 0...size.width),
                y: -50,
                size: CGFloat.random(in: 24...40),
                rotation: 0,
                opacity: 1.0
            )
        }

        for (index, _) in pieces.enumerated() {
            let randomDelay = Double.random(in: 0...1.0)
            let randomDuration = Double.random(in: 2.0...4.0)
            let endY = size.height + 100
            let drift = CGFloat.random(in: -50...50)
            let randomRotation = Double.random(in: -360...360)

            DispatchQueue.main.asyncAfter(deadline: .now() + randomDelay) {
                withAnimation(.easeIn(duration: randomDuration)) {
                    pieces[index].y = endY
                    pieces[index].x += drift
                    pieces[index].rotation = randomRotation
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + randomDelay + randomDuration * 0.7) {
                withAnimation(.easeOut(duration: randomDuration * 0.3)) {
                    pieces[index].opacity = 0.0
                }
            }
        }
    }
}

#Preview {
    @Previewable @State var manager = ProfileManager()
    let profile = Profile(
        name: "Emma",
        avatarImageData: nil,
        brushingEvents: [
            BrushingEvent(timestamp: Date()),
            BrushingEvent(timestamp: Date().addingTimeInterval(-3600)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-7200))
        ]
    )
    NavigationStack {
        ProfileDetailView(viewModel: ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        ))
    }
}
