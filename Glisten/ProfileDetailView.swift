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
            AmbientBackgroundView(accentColor: tintColor)

            List {
                // Header section: full-bleed avatar, name, messages
                Section {
                    VStack(spacing: 16) {
                        profileAvatarSection
                        if hasStatusMessages {
                            messagePanel
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                // Today
                todaySection

                // Previous
                previousSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)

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

    private var hasStatusMessages: Bool {
        viewModel.state.isBirthday || viewModel.state.isMuted
    }

    private var todayPromptTitle: String? {
        if viewModel.state.currentStreak > 0 {
            if viewModel.state.todayBrushCount >= 2 {
                return "Great job continuing your \(viewModel.state.currentStreak)-day streak"
            }
            return "Brush to continue your \(viewModel.state.currentStreak)-day streak"
        }
        if viewModel.state.todayBrushCount == 1 {
            return "Brush again today to start a streak"
        }
        return nil
    }

    private var todayPromptSubtitle: String? {
        guard viewModel.state.currentStreak > 0 else { return nil }
        if viewModel.state.todayBrushCount >= 2 {
            return "Today's brushing is complete."
        }
        return "Keep the streak alive with today's next brush."
    }

    private var isStreakActive: Bool {
        viewModel.state.currentStreak > 0
    }

    private var startBrushingButtonTitle: String {
        viewModel.state.todayBrushCount >= 2 ? "Brush Again Anyway" : "Start Brushing"
    }

    @ViewBuilder
    private var messagePanel: some View {
        VStack(spacing: 8) {
            if viewModel.state.isBirthday {
                Label("Happy Birthday, \(viewModel.state.profileName)!", systemImage: "birthday.cake")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }
            if viewModel.state.isMuted {
                Label("Your device is muted", systemImage: "speaker.slash.fill")
                    .font(.headline)
                    .foregroundStyle(.yellow)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.horizontal, 20)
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
        .padding(.bottom, 4)
    }

    private var todaySection: some View {
        Section(header: Text("Today")) {
            startBrushingRow

            ForEach(viewModel.todayBrushingEvents) { event in
                BrushingEventRow(
                    event: event,
                    photoService: viewModel.photoService,
                    onPhotoTapped: nil,
                    onDebugDelete: {
                        viewModel.deleteEvent(event)
                    },
                    shouldLoadThumbnail: viewModel.state.shouldLoadThumbnails,
                    timeOnly: true
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    if let identifier = event.photoLocalIdentifier {
                        viewModel.photoTapped(identifier: identifier)
                    }
                }
                .listRowInsets(EdgeInsets())
            }
        }
    }

    private var todayPromptInlineView: some View {
        return HStack(spacing: 12) {
            Image(systemName: "flame.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isStreakActive ? .orange : .secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                if let title = todayPromptTitle {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                }

                if let subtitle = todayPromptSubtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private var startBrushingRow: some View {
        VStack(spacing: 8) {
            if isStreakActive {
                todayPromptInlineView
            } else {
                let startBrushingTip = StartBrushingTip()
                let addMorePhotosTip = AddMorePhotosTip()
                let setUpRemindersTip = SetUpRemindersTip()
                TipView(startBrushingTip)
                TipView(addMorePhotosTip)
                TipView(setUpRemindersTip)
            }

            Button(action: {
                viewModel.state.navigateToBrushingActivity = true
            }) {
                Text(startBrushingButtonTitle)
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(tintColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(16)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
        .transaction { transaction in
            transaction.animation = nil
        }
        .background {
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
        }
    }

    @ViewBuilder
    private var previousSection: some View {
        if !viewModel.previousBrushingEvents.isEmpty {
            Section(header: Text("Previous")) {
                ForEach(viewModel.previousBrushingEvents) { event in
                    BrushingEventRow(
                        event: event,
                        photoService: viewModel.photoService,
                        onPhotoTapped: nil,
                        onDebugDelete: {
                            viewModel.deleteEvent(event)
                        },
                        shouldLoadThumbnail: viewModel.state.shouldLoadThumbnails
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let identifier = event.photoLocalIdentifier {
                            viewModel.photoTapped(identifier: identifier)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
                }

                if viewModel.hasMorePreviousEvents, let historyVM = viewModel.makeBrushingHistoryViewModel() {
                    NavigationLink(destination: BrushingHistoryView(viewModel: historyVM)) {
                        Text("View All Activity")
                    }
                    .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
                }
            }
        }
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
    let onDebugDelete: (() -> Void)?
    let shouldLoadThumbnail: Bool
    var timeOnly: Bool = false

    @State private var thumbnailImage: UIImage?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private var formattedDate: String {
        if timeOnly {
            return Self.timeFormatter.string(from: event.timestamp)
        }
        return Self.dateFormatter.string(from: event.timestamp)
    }

    var body: some View {
        HStack(spacing: 10) {
            if event.photoLocalIdentifier != nil {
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
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52))
                    .foregroundColor(.green)
                    .frame(width: 52, height: 52)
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
        .padding(.vertical, 16)
#if DEBUG
        .onLongPressGesture(minimumDuration: 0.8) {
            onDebugDelete?()
        }
#endif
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
            photoService: RealPhotoService()
        ))
    }
}
