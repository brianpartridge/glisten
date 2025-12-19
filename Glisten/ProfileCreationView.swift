//
//  ProfileCreationView.swift
//  Glisten
//
//  Created by Brian Partridge on 11/5/25.
//

import SwiftUI
import PhotosUI

struct ProfileCreationView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileManager: ProfileManager
    
    // Optional profile for edit mode
    let existingProfile: Profile?
    
    @State private var name: String = ""
    @State private var birthday: Date = Date()
    @State private var selectedImage: UIImage?
    @State private var showingImagePicker = false
    @State private var showingDeleteConfirmation = false
    @State private var selectedAlbumIdentifier: String?
    @State private var selectedAlbumTitle: String?
    @State private var showingAlbumPicker = false
    @State private var imageRevealStyle: ImageRevealStyle = .bubbles
    @State private var tintColor: ProfileColor = .blue
    
    var onProfileCreated: ((Profile) -> Void)?
    var onProfileDeleted: (() -> Void)?
    
    // Computed property to determine if we're editing
    private var isEditMode: Bool {
        existingProfile != nil
    }
    
    // Computed property for save button enabled state
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedImage != nil
    }
    
    init(profileManager: ProfileManager, existingProfile: Profile? = nil, onProfileCreated: ((Profile) -> Void)? = nil, onProfileDeleted: (() -> Void)? = nil) {
        self.profileManager = profileManager
        self.existingProfile = existingProfile
        self.onProfileCreated = onProfileCreated
        self.onProfileDeleted = onProfileDeleted
        
        // Initialize state with existing profile data if editing
        if let profile = existingProfile {
            _name = State(initialValue: profile.name)
            _birthday = State(initialValue: profile.birthday)
            _selectedImage = State(initialValue: profile.avatarImage)
            _selectedAlbumIdentifier = State(initialValue: profile.selectedAlbumIdentifier)
            _imageRevealStyle = State(initialValue: profile.imageRevealStyle)
            _tintColor = State(initialValue: profile.tintColor)
            
            // Load album title if we have an identifier
            if let albumId = profile.selectedAlbumIdentifier {
                let photoService = PhotoService()
                _selectedAlbumTitle = State(initialValue: photoService.getAlbumTitle(for: albumId))
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Profile Information")) {
                    TextField("Name", text: $name)
                    
                    DatePicker(
                        "Birthday",
                        selection: $birthday,
                        displayedComponents: .date
                    )
                }
                
                Section(header: Text("Avatar")) {
                    VStack(spacing: 16) {
                        if let selectedImage = selectedImage {
                            Image(uiImage: selectedImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 120, height: 120)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "person.circle.fill")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 120, height: 120)
                                .foregroundColor(.blue)
                        }
                        
                        Button(action: {
                            showingImagePicker = true
                        }) {
                            Label(
                                selectedImage == nil ? "Select Avatar" : "Change Avatar",
                                systemImage: "photo"
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
                }
                
                Section(header: Text("Photo Album")) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let albumTitle = selectedAlbumTitle {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Selected Album")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(albumTitle)
                                        .font(.body)
                                }
                                Spacer()
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        } else {
                            Text("Select a photo album to use for brushing photos")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Button(action: {
                            showingAlbumPicker = true
                        }) {
                            Label(
                                selectedAlbumTitle == nil ? "Select Album" : "Change Album",
                                systemImage: "photo.on.rectangle.angled"
                            )
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                Section(header: Text("Image Reveal Style"), footer: Text(imageRevealStyle.description)) {
                    Picker("Reveal Style", selection: $imageRevealStyle) {
                        ForEach(ImageRevealStyle.allCases, id: \.self) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                Section(header: Text("Profile Color"), footer: Text("Choose a color theme for this profile")) {
                    LazyVGrid(columns: [
                        GridItem(.adaptive(minimum: 60))
                    ], spacing: 16) {
                        ForEach(ProfileColor.allCases) { color in
                            Button(action: {
                                tintColor = color
                            }) {
                                VStack(spacing: 8) {
                                    ZStack {
                                        Circle()
                                            .fill(color.displayColor)
                                            .frame(width: 50, height: 50)
                                        
                                        if tintColor == color {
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
                    .padding(.vertical, 8)
                }
                
                if isEditMode {
                    Section {
                        Button(role: .destructive, action: {
                            showingDeleteConfirmation = true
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
            .navigationTitle(isEditMode ? "Edit Profile" : "New Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        saveProfile()
                    }
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingImagePicker) {
                ImagePicker(selectedImage: $selectedImage)
            }
            .sheet(isPresented: $showingAlbumPicker) {
                AlbumPickerView { identifier, title in
                    selectedAlbumIdentifier = identifier
                    selectedAlbumTitle = title
                }
            }
            .alert("Delete Profile", isPresented: $showingDeleteConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Delete", role: .destructive) {
                    deleteProfile()
                }
            } message: {
                Text("Are you sure you want to delete this profile? This action cannot be undone.")
            }
        }
    }
    
    private func saveProfile() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let imageData = selectedImage?.jpegData(compressionQuality: 0.8)
        
        if let existing = existingProfile {
            // Update existing profile
            let updatedProfile = Profile(
                id: existing.id,
                name: trimmedName,
                birthday: birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: selectedAlbumIdentifier,
                imageRevealStyle: imageRevealStyle,
                tintColor: tintColor,
                brushingEvents: existing.brushingEvents
            )
            profileManager.updateProfile(updatedProfile)
            onProfileCreated?(updatedProfile)
        } else {
            // Create new profile
            let profile = Profile(
                name: trimmedName,
                birthday: birthday,
                avatarImageData: imageData,
                selectedAlbumIdentifier: selectedAlbumIdentifier,
                imageRevealStyle: imageRevealStyle,
                tintColor: tintColor,
                brushingEvents: []
            )
            profileManager.addProfile(profile)
            onProfileCreated?(profile)
        }
        
        dismiss()
    }
    
    private func deleteProfile() {
        guard let profile = existingProfile else { return }
        
        profileManager.deleteProfile(profile)
        dismiss()
        onProfileDeleted?()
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
    ProfileCreationView(profileManager: ProfileManager())
}

