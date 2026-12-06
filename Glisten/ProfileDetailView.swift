//
//  ProfileDetailView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import TipKit
import UIKit
import GlistenCore

// Too long. A later PR splits it. AGENTS.md "Lint" lists each such file.
// swiftlint:disable file_length

struct ProfileDetailView: View { // swiftlint:disable:this type_body_length
    @State var viewModel: ProfileDetailViewModel
    /// True when hosted in `ProfilePagerView`, which then owns the ambient background and toolbar.
    var isEmbeddedInPager: Bool = false
    @Environment(\.dismiss) private var dismiss

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    private var avatarImage: UIImage? {
        guard let data = viewModel.state.avatarImageData else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        if isEmbeddedInPager {
            // `ProfilePagerView` pushes the brushing screen, outside its paged `TabView`.
            content
        } else {
            content.brushingActivityDestination(detailViewModel: Binding($viewModel))
        }
    }

    private var content: some View {
        ZStack {
            if !isEmbeddedInPager {
                AmbientBackgroundView(accentColor: tintColor)
            }

            List {
                // Header section: full-bleed avatar, name, messages
                Section {
                    VStack(spacing: 16) {
                        profileAvatarSection
                        if !viewModel.state.statusMessages.isEmpty {
                            messagePanel
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                // Token balance
                if viewModel.state.showsTokenBalance {
                    tokenBalanceSection
                }

                // Streak keeper CTA
                if viewModel.state.streakKeeperPrompt != nil {
                    streakKeeperPromptSection
                }

                // Today
                todaySection

                // Previous
                previousSection

                // View all activity
                viewAllActivitySection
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
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .tint(tintColor)
        .toolbar {
            if !isEmbeddedInPager {
                ProfileDetailToolbarItems(
                    muteWarningViewModel: viewModel.muteWarningViewModel,
                    onShowProfiles: { dismiss() },
                    onEdit: { viewModel.state.activeSheet = .parentalGate }
                )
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
            case .rewardsShop:
                if let shopVM = viewModel.rewardsShopViewModel {
                    RewardsShopView(viewModel: shopVM)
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
        // The album entries can name an album of another device. The check maps cloud
        // identifiers, so it is async (issue #96).
        .task(id: viewModel.albumCheckKey) {
            await viewModel.albumCheckNeeded()
        }
        .onChange(of: viewModel.state.tipParameters, initial: true) {
            // In the pager, only the selected page sends. A page next to it can stay alive.
            guard !isEmbeddedInPager else { return }
            viewModel.tipParametersChanged()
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
    private var messagePanel: some View {
        VStack(spacing: 8) {
            ForEach(viewModel.state.statusMessages) { message in
                if message.action != nil {
                    Button {
                        viewModel.statusMessageTapped(message)
                    } label: {
                        statusMessageLabel(message, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    statusMessageLabel(message, showsChevron: false)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private func statusMessageLabel(
        _ message: ProfileDetailViewModel.ViewState.StatusMessageModel,
        showsChevron: Bool
    ) -> some View {
        HStack {
            Label(message.text, systemImage: message.systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .font(.headline)
        .foregroundStyle(foregroundColor(for: message.tone))
        .padding(12)
        .background(backgroundColor(for: message.tone), in: RoundedRectangle(cornerRadius: 10))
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
            // The name below says who this is. The avatar adds nothing for VoiceOver.
            .accessibilityHidden(true)

            Text(viewModel.state.profileName)
                .font(.title)
                .fontWeight(.bold)
        }
        .padding(.top, 24)
        .padding(.bottom, 4)
    }

    private var tokenBalanceSection: some View {
        Section {
            HStack(spacing: 0) {
                Button {
                    viewModel.tokensTapped()
                } label: {
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            Image(systemName: "circle.hexagongrid.fill")
                                .foregroundStyle(.yellow)
                                .font(.title2)
                            Text("\(viewModel.state.tokenBalance)")
                                .font(.system(size: 48, weight: .bold))
                                .foregroundColor(tintColor)
                        }
                        HStack(spacing: 4) {
                            Text("Tokens")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.headline)
                        .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(viewModel.state.tokenBalance) tokens. Open rewards shop.")

                Divider()

                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(.orange)
                            .font(.title2)
                        Text("\(viewModel.state.currentStreak)")
                            .font(.system(size: 48, weight: .bold))
                            .foregroundColor(tintColor)
                    }
                    Text("Streak")
                        .font(.headline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var streakKeeperPromptSection: some View {
        if let prompt = viewModel.state.streakKeeperPrompt {
            Section {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "shield.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.blue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(prompt.title)
                                .font(.subheadline.weight(.semibold))
                            Text(prompt.subtitle)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }

                    Button {
                        viewModel.saveStreakTapped()
                    } label: {
                        Text(prompt.buttonTitle)
                            .font(.headline)
                            .foregroundColor(prompt.canAfford ? .white : tintColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(prompt.canAfford ? tintColor : tintColor.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
            }
        }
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
                    if event.hasPhoto {
                        Task { await viewModel.photoTapped(event) }
                    }
                }
                .listRowInsets(EdgeInsets())
            }
        }
    }

    @ViewBuilder
    private var todayPromptInlineView: some View {
        if let prompt = viewModel.state.todayPrompt {
            HStack(spacing: 12) {
                Image(systemName: prompt.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(foregroundColor(for: prompt.tone))
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 3) {
                    Text(prompt.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(foregroundColor(for: prompt.tone))

                    if let subtitle = prompt.subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    private var startBrushingRow: some View {
        VStack(spacing: 8) {
            if viewModel.state.todayPrompt != nil {
                todayPromptInlineView
            } else {
                let startBrushingTip = StartBrushingTip()
                let addMorePhotosTip = AddMorePhotosTip()
                let setUpRemindersTip = SetUpRemindersTip()
                TipView(startBrushingTip)
                TipView(addMorePhotosTip)
                TipView(setUpRemindersTip)
            }

            Button {
                viewModel.startBrushingButtonTapped()
            } label: {
                Text(viewModel.state.todayPrompt?.buttonTitle ?? "Start Brushing")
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
    }

    private func foregroundColor(for tone: ProfileDetailViewModel.ViewState.MessageTone) -> Color {
        switch tone {
        case .accent:
            return .orange
        case .success:
            return .green
        case .warning:
            return .yellow
        }
    }

    private func backgroundColor(for tone: ProfileDetailViewModel.ViewState.MessageTone) -> Color {
        switch tone {
        case .accent:
            return .orange.opacity(0.15)
        case .success:
            return .green.opacity(0.15)
        case .warning:
            return .yellow.opacity(0.15)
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
                        if event.hasPhoto {
                            Task { await viewModel.photoTapped(event) }
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
                }
            }
        }
    }

    @ViewBuilder
    private var viewAllActivitySection: some View {
        if viewModel.state.showsViewAllActivity, let historyVM = viewModel.makeBrushingHistoryViewModel() {
            Section {
                NavigationLink(destination: BrushingHistoryView(viewModel: historyVM)) {
                    Text("View All Activity")
                }
                .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.8))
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
    let photoService: any PhotoService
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
            if event.hasPhoto {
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
                .accessibilityHidden(true)
            } else if event.isStreakKeeper {
                Image(systemName: "shield.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.blue)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52))
                    .foregroundColor(.green)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(event.isStreakKeeper ? "Streak Keeper" : "Brushed")
                    .font(.headline)

                Text(formattedDate)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if event.hasPhoto {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
#if DEBUG
        .onLongPressGesture(minimumDuration: 0.8) {
            onDebugDelete?()
        }
#endif
        // Sync or a restore can change the photo of an event, so the photo identifiers are in
        // the key too.
        .task(id: ThumbnailKey(
            shouldLoad: shouldLoadThumbnail,
            localIdentifier: event.photoLocalIdentifier,
            cloudIdentifier: event.photoCloudIdentifier
        )) {
            thumbnailImage = nil
            if shouldLoadThumbnail, event.hasPhoto {
                await loadThumbnail()
            }
        }
    }

    private struct ThumbnailKey: Equatable {
        let shouldLoad: Bool
        let localIdentifier: String?
        let cloudIdentifier: String?
    }

    /// The photo can come from another device, so this finds its local identifier on this
    /// device first (issue #96). A cancelled load sets no image, because a newer load runs.
    private func loadThumbnail() async {
        _ = await photoService.requestAuthorization()
        guard let identifier = await photoService.photoIdentifierOnThisDevice(for: event),
              !Task.isCancelled else { return }
        let data = await photoService.loadThumbnailData(for: identifier)
        guard !Task.isCancelled, let data else { return }
        thumbnailImage = UIImage(data: data)
    }
}

// MARK: - Toolbar

/// The leading "profiles" and trailing "edit" buttons. Declared once by whichever view
/// owns the navigation bar — `ProfileDetailView` on its own, or `ProfilePagerView`.
struct ProfileDetailToolbarItems: ToolbarContent {
    let muteWarningViewModel: MuteWarningViewModel
    let onShowProfiles: () -> Void
    let onEdit: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button(action: onShowProfiles) {
                Image(systemName: "person.2.fill")
            }
            .accessibilityLabel("Brushers")
        }
        MuteWarningToolbarItem(viewModel: muteWarningViewModel, isFollowedBySpacer: true)
        ToolbarItem(placement: .navigationBarTrailing) {
            Button(action: onEdit) {
                Image(systemName: "pencil")
            }
            .accessibilityLabel("Edit Profile")
        }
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
        pieces = (0..<50).map { index in
            BirthdayConfettiPiece(
                id: index,
                emoji: emojis.randomElement() ?? "🎉",
                x: CGFloat.random(in: 0...size.width),
                y: -50,
                size: CGFloat.random(in: 24...40),
                rotation: 0,
                opacity: 1.0
            )
        }

        for index in pieces.indices {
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

// MARK: - Brushing activity navigation

extension View {
    /// Pushes `BrushingActivityView` while the detail view model asks for it.
    ///
    /// Apply this outside lazy and paged containers. A `navigationDestination` inside a page of a
    /// paged `TabView` can fail to push, or can push for the wrong page. So `ProfilePagerView`
    /// applies it to the `TabView`, bound to the selected page's view model.
    func brushingActivityDestination(detailViewModel: Binding<ProfileDetailViewModel?>) -> some View {
        modifier(BrushingActivityDestination(detailViewModel: detailViewModel))
    }
}

/// The detail view model creates the brushing view model when the brush starts, from the current
/// profile. The destination only shows it. So an edit between two brushes cannot leave a stale one.
private struct BrushingActivityDestination: ViewModifier {
    @Binding var detailViewModel: ProfileDetailViewModel?

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $detailViewModel.isNavigatingToBrushingActivity) {
                if let detailViewModel, let activityViewModel = detailViewModel.brushingActivityViewModel {
                    BrushingActivityView(viewModel: activityViewModel)
                        .id(ObjectIdentifier(activityViewModel))
                        .onDisappear {
                            detailViewModel.brushingActivityDisappeared(activityViewModel)
                        }
                }
            }
    }
}

extension Optional where Wrapped == ProfileDetailViewModel {
    fileprivate var isNavigatingToBrushingActivity: Bool {
        get { self?.state.navigateToBrushingActivity ?? false }
        set { self?.state.navigateToBrushingActivity = newValue }
    }
}

extension BrushingActivityServices {
    /// The real sound manager and UIKit closures for the brushing screen.
    static var live: BrushingActivityServices {
        BrushingActivityServices(
            makeSoundManager: { RealSoundManager() },
            onSetIdleTimerDisabled: { disabled in
                UIApplication.shared.isIdleTimerDisabled = disabled
            },
            onObserveBackground: { callback in
                NotificationCenter.default.addObserver(
                    forName: UIApplication.willResignActiveNotification,
                    object: nil,
                    queue: .main
                ) { _ in
                    Task { @MainActor in callback() }
                }
            },
            onRemoveBackgroundObserver: { observer in
                NotificationCenter.default.removeObserver(observer)
            },
            brushingDuration: { Self.debugBrushingDuration },
            brushingControlStyle: { Self.debugBrushingControlStyle }
        )
    }

    /// The duration from the debug menu. Builds without DEBUG_MENU never read it.
    private static var debugBrushingDuration: TimeInterval? {
        #if DEBUG_MENU
        BrushingDurationOverride().value
        #else
        nil
        #endif
    }

    /// The control style from the debug menu. Builds without DEBUG_MENU use the legacy controls.
    private static var debugBrushingControlStyle: BrushingControlStyle {
        #if DEBUG_MENU
        BrushingControlStyleOverride().value
        #else
        .legacy
        #endif
    }
}

// `EventWrites.insertForPreview` is DEBUG only.
#if DEBUG
#Preview {
    // A preview uses an in-memory database. A failure must stop the preview.
    // swiftlint:disable:next force_try
    @Previewable @State var manager = { try! bootstrapGlisten(); return ProfileManager() }()
    let profile = Profile(name: "Emma", birthday: Date(), avatarImageData: nil)
    let _ = {
        manager.addProfile(profile)
        EventWrites.insertForPreview([0, -3600, -7200].map {
            BrushingEvent(profileID: profile.id, timestamp: Date().addingTimeInterval($0))
        })
    }()
    NavigationStack {
        ProfileDetailView(viewModel: ProfileDetailViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: RealPhotoService()
        ))
    }
}
#endif
