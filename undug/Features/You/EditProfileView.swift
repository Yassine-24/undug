import PhotosUI
import SwiftUI
import UIKit

struct EditProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var displayName = ""
    @State private var username = ""
    @State private var bio = ""
    @State private var genres: Set<Genre> = []
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var preview: UIImage?
    @State private var availability: String?
    @State private var saving = false
    @State private var error: String?
    @State private var checkTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            profileImage
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Name") {
                    TextField("Display name", text: $displayName)
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: username) { _, next in
                            scheduleAvailabilityCheck(next)
                        }
                    if let availability {
                        Text(availability)
                            .font(.footnote)
                            .foregroundStyle(availability == "Available" ? Palette.chartreuse : Palette.sand)
                    }
                }

                Section("Bio") {
                    TextField("A short bio", text: $bio, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("Genres") {
                    ForEach(Genre.allCases) { genre in
                        Button {
                            if genres.contains(genre) { genres.remove(genre) } else { genres.insert(genre) }
                        } label: {
                            HStack {
                                Text(genre.title).foregroundStyle(Palette.ivory)
                                Spacer()
                                if genres.contains(genre) {
                                    Image(systemName: "checkmark").foregroundStyle(Palette.warmHighlight)
                                }
                            }
                        }
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background { UndugBackground() }
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        Task { await save() }
                    }
                    .disabled(saving || username.trimmingCharacters(in: .whitespaces).count < 2)
                }
            }
            .onAppear(perform: load)
            .onChange(of: photoItem) { _, item in
                Task { await importPhoto(item) }
            }
        }
        .accessibilityIdentifier("editProfile")
    }

    private var profileImage: some View {
        Group {
            if let preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFill()
            } else if let local = MediaLibrary.artwork(named: model.profile.photoFileName) {
                Image(uiImage: local)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Palette.sand)
                    .padding(18)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(Circle())
        .overlay(Circle().stroke(Palette.warmHighlight.opacity(0.4), lineWidth: 1))
    }

    private func load() {
        displayName = model.profile.displayName.isEmpty ? (model.profile.username ?? "") : model.profile.displayName
        username = model.profile.username ?? model.currentUser?.username ?? ""
        bio = model.profile.bio
        genres = Set(model.profile.favoriteGenres)
    }

    private func scheduleAvailabilityCheck(_ value: String) {
        checkTask?.cancel()
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            availability = "Username must be at least 2 characters"
            return
        }
        if trimmed.caseInsensitiveCompare(model.currentUser?.username ?? "") == .orderedSame {
            availability = "Available"
            return
        }
        checkTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do {
                let available = try await APIClient.shared.usernameAvailable(trimmed)
                availability = available ? "Available" : "Taken"
            } catch {
                availability = nil
            }
        }
    }

    private func importPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        let cropped = cropProfile(image)
        preview = cropped
        photoData = cropped.jpegData(compressionQuality: 0.86)
    }

    private func cropProfile(_ image: UIImage) -> UIImage {
        let window = PhotoFit.cropWindow(imageSize: PhotoFit.pixelSize(of: image), cardAspect: 1)
        guard let cgImage = image.cgImage else { return image }
        let rect = CGRect(
            x: window.origin.x * CGFloat(cgImage.width),
            y: window.origin.y * CGFloat(cgImage.height),
            width: window.size.width * CGFloat(cgImage.width),
            height: window.size.height * CGFloat(cgImage.height)
        )
        guard let cropped = cgImage.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    private func save() async {
        saving = true
        defer { saving = false }
        if let message = await model.saveEditedProfile(
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            genres: Array(genres),
            photo: photoData
        ) {
            error = message
            return
        }
        dismiss()
    }
}
