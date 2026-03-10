//
//  ProfileDetailView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct ProfileDetailView: View {
    var profileManager: ProfileManager
    @State private var profile: Profile
    @State private var showingEditProfile = false
    @State private var navigateToBrushingActivity = false
    @State private var selectedPhotoIdentifier: String?
    @State private var showingFullscreenPhoto = false
    @State private var photoService = PhotoService()
    @State private var recentBrushingEvents: [BrushingEvent] = []
    @State private var shouldLoadThumbnails = false
    @State private var showConfetti = false
    @State private var hasShownBirthdayConfetti = false
    @State private var isMuted: Bool = false
    
    var onProfileDeleted: (() -> Void)?

    private enum Constants {
        static let recentBrushingEventsLimit: Int = 3
    }

    private var hasMoreBrushingEvents: Bool {
        profile.brushingEvents.count > Constants.recentBrushingEventsLimit
    }
    
    // Updates the cached recent events when profile changes
    private func updateRecentEvents() {
        recentBrushingEvents = Array(
            profile.brushingEvents
                .sorted(by: { $0.timestamp > $1.timestamp })
                .prefix(Constants.recentBrushingEventsLimit)
        )
    }

    init(profileManager: ProfileManager, profile: Profile, onProfileDeleted: (() -> Void)? = nil) {
        self.profileManager = profileManager
        _profile = State(initialValue: profile)
        self.onProfileDeleted = onProfileDeleted
    }
    
    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 32) {
                    profileAvatarSection
                    startBrushingButton
                    messagePanel
                    recentActivitySection
                    Spacer()
                }
            }
            
            if showConfetti {
                BirthdayConfettiView()
                    .allowsHitTesting(false)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(profile.tintColor.color)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Edit") {
                    showingEditProfile = true
                }
            }
        }
        .sheet(isPresented: $showingEditProfile) {
            ProfileCreationView(viewModel: ProfileCreationViewModel(
                profileManager: profileManager,
                existingProfile: profile,
                dismiss: { showingEditProfile = false },
                onProfileCreated: { updatedProfile in
                    profile = updatedProfile
                },
                onProfileDeleted: {
                    onProfileDeleted?()
                }
            ))
        }
        .fullScreenCover(item: Binding(
            get: { showingFullscreenPhoto && selectedPhotoIdentifier != nil ? PhotoIdentifierWrapper(id: selectedPhotoIdentifier!) : nil },
            set: { newValue in
                showingFullscreenPhoto = (newValue != nil)
                if newValue == nil {
                    selectedPhotoIdentifier = nil
                }
            }
        )) { wrapper in
            FullscreenPhotoView(photoIdentifier: wrapper.id)
        }
        .onAppear {
            updateRecentEvents()
            Mute.shared.notify = { muted in
                isMuted = muted
            }
            Mute.shared.check()
            // Defer thumbnail loading until after navigation animation completes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                shouldLoadThumbnails = true
            }
        }
        .task {
            // Trigger confetti on birthday (only once per view instance)
            guard isBirthday && !hasShownBirthdayConfetti else { return }
            hasShownBirthdayConfetti = true
            showConfetti = true
            // Hide confetti after animation completes (~5 seconds)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            showConfetti = false
        }
        .onChange(of: profile.brushingEvents) { oldValue, newValue in
            updateRecentEvents()
        }
    }
    
    // MARK: - Subviews
    
    private var isBirthday: Bool {
        BirthdayCheck.isBirthday(profile.birthday)
    }
    
    @ViewBuilder
    private var messagePanel: some View {
        if isBirthday {
            Label("Happy Birthday, \(profile.name)!", systemImage: "birthday.cake")
                .font(.headline)
                .foregroundStyle(.green)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 32)
        }
        if isMuted {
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
                if let avatarImage = profile.avatarImage {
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
                        .foregroundColor(profile.tintColor.color)
                }
                
                // Color ring indicator
                Circle()
                    .stroke(profile.tintColor.color, lineWidth: 4)
                    .frame(width: 128, height: 128)
            }
            
            Text(profile.name)
                .font(.title)
                .fontWeight(.bold)
        }
        .padding(.top, 24)
    }
    
    private var startBrushingButton: some View {
        VStack {
            NavigationLink(destination: BrushingActivityView(
                profileManager: profileManager,
                profile: profile,
                onBrushingCompleted: {
                    refreshProfile()
                }
            ), isActive: $navigateToBrushingActivity) {
                EmptyView()
            }
            .hidden()
            
            Button(action: {
                navigateToBrushingActivity = true
            }) {
                Text("Start Brushing")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(profile.tintColor.color)
                    .cornerRadius(16)
            }
            .padding(.horizontal, 32)
        }
    }
    
    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !recentBrushingEvents.isEmpty {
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
            
            if hasMoreBrushingEvents {
                NavigationLink(destination: BrushingHistoryView(viewModel: BrushingHistoryViewModel(profile: profile, photoService: photoService))) {
                    Text("View All")
                        .font(.body)
                        .foregroundColor(profile.tintColor.color)
                }
            }
        }
        .padding(.horizontal, 32)
    }
    
    private var recentEventsList: some View {
        LazyVStack(spacing: 0) {
            ForEach(recentBrushingEvents) { event in
                BrushingEventRow(
                    event: event,
                    photoService: photoService,
                    onPhotoTapped: { identifier in
                        print("🎯 Setting photo identifier: \(identifier)")
                        selectedPhotoIdentifier = identifier
                        print("🎯 Showing fullscreen photo")
                        showingFullscreenPhoto = true
                    },
                    shouldLoadThumbnail: shouldLoadThumbnails
                )
                
                if event.id != recentBrushingEvents.last?.id {
                    Divider()
                        .padding(.leading, 92)
                }
            }
        }
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .padding(.horizontal, 16)
    }
    
    private func refreshProfile() {
        // Refresh the profile from the manager to get updated brushing events
        if let updatedProfile = profileManager.getProfile(by: profile.id) {
            profile = updatedProfile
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
    let shouldLoadThumbnail: Bool
    
    @State private var thumbnailImage: UIImage?
    
    // Shared DateFormatter to avoid expensive recreation on every render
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
            // Photo thumbnail or checkmark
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
                print("🖼️ Row tapped with identifier: \(identifier)")
                onPhotoTapped?(identifier)
            }
        }
        .task(id: shouldLoadThumbnail) {
            // Load thumbnails when shouldLoadThumbnail becomes true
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
        // Create pieces starting from the top, spread across the width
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
        
        // Animate each piece falling down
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
            
            // Fade out near the end
            DispatchQueue.main.asyncAfter(deadline: .now() + randomDelay + randomDuration * 0.7) {
                withAnimation(.easeOut(duration: randomDuration * 0.3)) {
                    pieces[index].opacity = 0.0
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ProfileDetailView(
            profileManager: ProfileManager(),
            profile: Profile(
                name: "Emma",
                avatarImageData: nil,
                brushingEvents: [
                    BrushingEvent(timestamp: Date()),
                    BrushingEvent(timestamp: Date().addingTimeInterval(-3600)),
                    BrushingEvent(timestamp: Date().addingTimeInterval(-7200))
                ]
            )
        )
    }
}

