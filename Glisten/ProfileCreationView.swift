//
//  ProfileCreationView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import PhotosUI

struct ProfileCreationView: View {
    struct ViewState: Equatable, Sendable {
        var name: String = ""
        var birthdayMonth: Int = 1
        var birthdayDay: Int = 1
        var avatarImageData: Data?
        var selectedAlbumIdentifier: String?
        var selectedAlbumTitle: String?
        var imageRevealStyle: ImageRevealStyle = .bubbles
        var tintColor: ProfileColor = .blue
        var isEditMode: Bool = false
        var showingImagePicker: Bool = false
        var showingAlbumPicker: Bool = false
        var showingColorPicker: Bool = false
        var showingDeleteConfirmation: Bool = false
        var brushingReminder: BrushingReminder = .default
    }

    @State var viewModel: ProfileCreationViewModel

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Profile Information")) {
                    TextField("Name", text: $viewModel.state.name)

                    HStack {
                        Text("Birthday")
                        Spacer()
                        Picker("Month", selection: $viewModel.state.birthdayMonth) {
                            ForEach(1...12, id: \.self) { month in
                                Text(Calendar.current.monthSymbols[month - 1]).tag(month)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()

                        Picker("Day", selection: $viewModel.state.birthdayDay) {
                            ForEach(1...31, id: \.self) { day in
                                Text("\(day)").tag(day)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }

                }

                Section(header: Text("Avatar")) {
                    HStack(spacing: 16) {
                        ZStack {
                            if let avatarImage = viewModel.avatarImage {
                                Image(uiImage: avatarImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 72, height: 72)
                                    .clipShape(Circle())
                            } else {
                                Image(systemName: "person.circle.fill")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 72, height: 72)
                                    .foregroundColor(viewModel.state.tintColor.displayColor)
                            }

                            Circle()
                                .stroke(viewModel.state.tintColor.displayColor, lineWidth: 3)
                                .frame(width: 78, height: 78)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 12) {
                            Button {
                                viewModel.state.showingImagePicker = true
                            } label: {
                                HStack {
                                    Text(viewModel.avatarImage == nil ? "Select Photo" : "Change Photo")
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.state.showingColorPicker = true
                            } label: {
                                HStack {
                                    Text("Change Color")
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(header: Text("Photo Album")) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Choose photos that will be revealed during brushing. The brusher will uncover a new photo each session!")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        if let albumTitle = viewModel.state.selectedAlbumTitle {
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(albumTitle)
                                        .font(.body)
                                        .fontWeight(.medium)
                                    Text("Album selected")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }

                        Button(action: {
                            viewModel.state.showingAlbumPicker = true
                        }) {
                            HStack {
                                Spacer()
                                Text(viewModel.state.selectedAlbumTitle == nil ? "Select Album" : "Change Album")
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)

                        if viewModel.state.selectedAlbumIdentifier == nil {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("How to set up an album:")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                Text("Open Photos \u{2192} Albums tab \u{2192} + \u{2192} New Album \u{2192} Add 10\u{2013}20 of the brusher's favorite photos")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(header: Text("Image Reveal Style"), footer: Text(viewModel.state.imageRevealStyle.description)) {
                    Picker("Reveal Style", selection: $viewModel.state.imageRevealStyle) {
                        ForEach(ImageRevealStyle.allCases, id: \.self) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section(header: Text("Reminders"), footer: Text("Dentists recommend brushing morning and bedtime. We'll send a friendly reminder.")) {
                    Toggle("Morning Reminder", isOn: $viewModel.state.brushingReminder.morningEnabled)

                    if viewModel.state.brushingReminder.morningEnabled {
                        DatePicker(
                            "Morning Time",
                            selection: viewModel.morningTimeBinding,
                            displayedComponents: .hourAndMinute
                        )
                    }

                    Toggle("Evening Reminder", isOn: $viewModel.state.brushingReminder.eveningEnabled)

                    if viewModel.state.brushingReminder.eveningEnabled {
                        DatePicker(
                            "Evening Time",
                            selection: viewModel.eveningTimeBinding,
                            displayedComponents: .hourAndMinute
                        )
                    }
                }

                if viewModel.state.isEditMode {
                    Section {
                        Button(role: .destructive, action: {
                            viewModel.deleteButtonTapped()
                        }) {
                            HStack {
                                Spacer()
                                Text("Delete Profile")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(viewModel.state.isEditMode ? "Edit Profile" : "New Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        viewModel.cancelButtonTapped()
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        viewModel.saveButtonTapped()
                    }
                    .disabled(!viewModel.canSave)
                }
            }
            .sheet(isPresented: $viewModel.state.showingImagePicker) {
                ImagePicker(selectedImage: Binding(
                    get: { viewModel.avatarImage },
                    set: { viewModel.imageSelected($0) }
                ))
            }
            .sheet(isPresented: $viewModel.state.showingAlbumPicker) {
                AlbumPickerView { identifier, title in
                    viewModel.albumSelected(identifier: identifier, title: title)
                }
            }
            .sheet(isPresented: $viewModel.state.showingColorPicker) {
                NavigationStack {
                    ColorPickerView(selectedColor: $viewModel.state.tintColor)
                }
            }
            .alert("Delete Profile", isPresented: $viewModel.state.showingDeleteConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Delete", role: .destructive) {
                    viewModel.deleteConfirmed()
                }
            } message: {
                Text("Are you sure you want to delete this profile? This action cannot be undone.")
            }
        }
    }
}

// MARK: - Color Picker

struct ColorPickerView: View {
    @Binding var selectedColor: ProfileColor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [
                GridItem(.adaptive(minimum: 60))
            ], spacing: 16) {
                ForEach(ProfileColor.allCases) { color in
                    Button {
                        selectedColor = color
                        dismiss()
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(color.displayColor)
                                    .frame(width: 50, height: 50)

                                if selectedColor == color {
                                    Circle()
                                        .stroke(Color.primary, lineWidth: 3)
                                        .frame(width: 56, height: 56)

                                    Image(systemName: "checkmark")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundColor(.white)
                                }
                            }

                            Text(color.rawValue)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("Profile Color")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}

// MARK: - Image Picker

struct ImagePicker: UIViewControllerRepresentable {
    @Binding var selectedImage: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker

        init(_ parent: ImagePicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            if let image = info[.editedImage] as? UIImage {
                parent.selectedImage = image
            } else if let image = info[.originalImage] as? UIImage {
                parent.selectedImage = image
            }

            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

#Preview {
    ProfileCreationView(viewModel: ProfileCreationViewModel(
        profileManager: ProfileManager(),
        dismiss: {}
    ))
}
