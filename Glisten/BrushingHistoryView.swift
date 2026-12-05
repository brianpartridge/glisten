//
//  BrushingHistoryView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import GlistenCore

struct BrushingHistoryView: View {
    @State var viewModel: BrushingHistoryViewModel

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    var body: some View {
        List {
            if !viewModel.state.isEditing {
                Section {
                    HStack(spacing: 0) {
                        VStack(spacing: 4) {
                            Text("\(viewModel.state.totalCount)")
                                .font(.system(size: 48, weight: .bold))
                                .foregroundColor(tintColor)
                            Text("Total")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        Divider()

                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: "trophy.fill")
                                    .foregroundStyle(.yellow)
                                    .font(.title2)
                                Text("\(viewModel.state.longestStreak)")
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundColor(tintColor)
                            }
                            Text("Best Streak")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.vertical, 8)
                    .listRowSeparator(.hidden)
                }
            }

            if !viewModel.state.hasEvents {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "list.bullet.clipboard")
                            .font(.system(size: 50))
                            .foregroundColor(.secondary)
                        Text("No brushing events yet")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                ForEach(viewModel.groupedEvents, id: \.0) { monthYear, events in
                    Section(header: Text(monthYear)) {
                        ForEach(events) { event in
                            BrushingEventRow(
                                event: event,
                                photoService: viewModel.photoServiceForRows,
                                onPhotoTapped: nil,
                                onDebugDelete: {
                                    viewModel.deleteEvent(event)
                                },
                                shouldLoadThumbnail: viewModel.state.shouldLoadThumbnails
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if viewModel.state.isEditing {
                                    viewModel.eventTapped(event)
                                } else if let identifier = event.photoLocalIdentifier {
                                    viewModel.photoTapped(identifier: identifier)
                                }
                            }
                            .listRowInsets(EdgeInsets())
                            .overlay(alignment: .trailing) {
                                if viewModel.state.isEditing {
                                    Button(role: .destructive) {
                                        viewModel.deleteEvent(event)
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .font(.title2)
                                            .foregroundStyle(.red)
                                    }
                                    .accessibilityLabel("Delete")
                                    .padding(.trailing, 16)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.large)
        .navigationBarBackButtonHidden(viewModel.state.isEditing)
        .tint(tintColor)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if viewModel.state.isEditing {
                    HStack(spacing: 16) {
                        Button {
                            viewModel.addEventTapped()
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add Brush")
                        Button("Done") {
                            viewModel.doneEditingTapped()
                        }
                        .fontWeight(.semibold)
                    }
                } else {
                    Button {
                        viewModel.editButtonTapped()
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("Edit Activity")
                }
            }
        }
        .onAppear {
            // Defer thumbnail loading until after navigation animation completes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                viewModel.viewAppeared()
            }
        }
        .sheet(item: Binding(
            get: { viewModel.state.activeSheet },
            set: { viewModel.state.activeSheet = $0 }
        )) { sheet in
            switch sheet {
            case .parentalGate:
                ParentalGateView(tintColor: tintColor) {
                    viewModel.parentalGateSucceeded()
                }
            case .editEvent(let event):
                BrushingEventEditorView(
                    initialTimestamp: event?.timestamp,
                    tintColor: tintColor,
                    onSave: { newTimestamp in
                        viewModel.saveEvent(timestamp: newTimestamp, existingEvent: event)
                    }
                )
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
    }
}

// MARK: - Event Editor

struct BrushingEventEditorView: View {
    let initialTimestamp: Date?
    let tintColor: Color
    let onSave: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var timestamp: Date

    init(initialTimestamp: Date?, tintColor: Color, onSave: @escaping (Date) -> Void) {
        self.initialTimestamp = initialTimestamp
        self.tintColor = tintColor
        self.onSave = onSave
        _timestamp = State(initialValue: initialTimestamp ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Date & Time")) {
                    DatePicker(
                        "When",
                        selection: $timestamp,
                        in: ...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }
            }
            .navigationTitle(initialTimestamp == nil ? "Add Event" : "Edit Event")
            .navigationBarTitleDisplayMode(.inline)
            .tint(tintColor)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(timestamp)
                        dismiss()
                    }
                }
            }
        }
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
        let offsets: [TimeInterval] = [0, -3600, -86400, -86400 * 7, -86400 * 30, -86400 * 60]
        EventWrites.insertForPreview(offsets.map {
            BrushingEvent(profileID: profile.id, timestamp: Date().addingTimeInterval($0))
        })
    }()
    NavigationStack {
        BrushingHistoryView(viewModel: BrushingHistoryViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: RealPhotoService()
        ))
    }
}
#endif
