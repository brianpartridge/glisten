//
//  BrushingHistoryView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI

struct BrushingHistoryView: View {
    struct ViewState: Equatable, Sendable {
        var totalCount: Int = 0
        var profileTintColorRawValue: String = ProfileColor.blue.rawValue
        var longestStreak: Int = 0
        var hasEvents: Bool = false
        var shouldLoadThumbnails: Bool = false
        var fullscreenPhotoIdentifier: String?
        var isEditing: Bool = false

        enum ActiveSheet: Equatable, Sendable, Identifiable {
            case parentalGate
            case editEvent(BrushingEvent?)

            var id: String {
                switch self {
                case .parentalGate: return "parentalGate"
                case .editEvent(let event): return "editEvent-\(event?.id.uuidString ?? "new")"
                }
            }
        }

        var activeSheet: ActiveSheet?
    }

    @State var viewModel: BrushingHistoryViewModel

    private var tintColor: Color {
        (ProfileColor(rawValue: viewModel.state.profileTintColorRawValue) ?? .blue).color
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24, pinnedViews: []) {
                // Summary Section
                if !viewModel.state.isEditing {
                HStack(spacing: 12) {
                    // Total count
                    VStack(spacing: 4) {
                        Text("\(viewModel.state.totalCount)")
                            .font(.system(size: 48, weight: .bold))
                            .foregroundColor(tintColor)

                        Text("Total")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.secondarySystemBackground))
                    )

                    // Longest streak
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
                    .padding(.vertical, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.secondarySystemBackground))
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                }

                // Events by month
                if !viewModel.state.hasEvents {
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
                } else {
                    ForEach(viewModel.groupedEvents, id: \.0) { monthYear, events in
                        VStack(alignment: .leading, spacing: 12) {
                            // Month/Year header
                            Text(monthYear)
                                .font(.title3)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 16)

                            // Events for this month
                            LazyVStack(spacing: 0) {
                                ForEach(events) { event in
                                    BrushingEventRow(
                                        event: event,
                                        photoService: viewModel.photoServiceForRows,
                                        onPhotoTapped: viewModel.state.isEditing
                                            ? nil
                                            : { identifier in
                                                viewModel.photoTapped(identifier: identifier)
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
                                    .overlay(alignment: .trailing) {
                                        if viewModel.state.isEditing {
                                            Button(role: .destructive) {
                                                viewModel.deleteEvent(event)
                                            } label: {
                                                Image(systemName: "minus.circle.fill")
                                                    .font(.title2)
                                                    .foregroundStyle(.red)
                                            }
                                            .padding(.trailing, 16)
                                        }
                                    }

                                    if event.id != events.last?.id {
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
                }
            }
        }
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
                    event: event,
                    tintColor: tintColor,
                    onSave: { savedEvent in
                        viewModel.saveEvent(savedEvent, replacing: event?.id)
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
    let existingEvent: BrushingEvent?
    let tintColor: Color
    let onSave: (BrushingEvent) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var timestamp: Date

    init(event: BrushingEvent?, tintColor: Color, onSave: @escaping (BrushingEvent) -> Void) {
        self.existingEvent = event
        self.tintColor = tintColor
        self.onSave = onSave
        _timestamp = State(initialValue: event?.timestamp ?? Date())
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
            .navigationTitle(existingEvent == nil ? "Add Event" : "Edit Event")
            .navigationBarTitleDisplayMode(.inline)
            .tint(tintColor)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let event = BrushingEvent(
                            id: existingEvent?.id ?? UUID(),
                            timestamp: timestamp,
                            photoLocalIdentifier: existingEvent?.photoLocalIdentifier
                        )
                        onSave(event)
                        dismiss()
                    }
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
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400 * 7)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400 * 30)),
            BrushingEvent(timestamp: Date().addingTimeInterval(-86400 * 60))
        ]
    )
    NavigationStack {
        BrushingHistoryView(viewModel: BrushingHistoryViewModel(
            profileManager: manager,
            profileId: profile.id,
            photoService: PhotoService()
        ))
    }
}
