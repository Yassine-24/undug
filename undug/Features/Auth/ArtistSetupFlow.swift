import PhotosUI
import SwiftUI
import UIKit

struct ArtistSetupFlow: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var bio = ""
    @State private var links = ""
    @State private var genres: Set<Genre> = []
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var preview: UIImage?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Set up your artist profile so listeners know who you are. You can skip and finish this later.")
                        .foregroundStyle(.secondary)
                }
                Section("Artist") {
                    TextField("Artist name", text: $name)
                    TextField("Bio", text: $bio, axis: .vertical)
                    TextField("Links", text: $links)
                        .textInputAutocapitalization(.never)
                }
                Section("Photo") {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        HStack {
                            if let preview {
                                Image(uiImage: preview).resizable().scaledToFill()
                                    .frame(width: 56, height: 56).clipShape(Circle())
                            }
                            Text(preview == nil ? "Choose photo" : "Replace photo")
                        }
                    }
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
                Section {
                    Button(busy ? "Saving…" : "Save and continue") {
                        Task { await save() }
                    }
                    .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Skip for now") {
                        Task { await model.skipArtistSetup() }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { UndugBackground() }
            .navigationTitle("Artist profile")
            .onAppear {
                if name.isEmpty { name = model.currentUser?.username ?? "" }
            }
            .onChange(of: photoItem) { _, item in
                Task { await importPhoto(item) }
            }
        }
        .accessibilityIdentifier("artistSetup")
    }

    private func importPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = image.jpegData(compressionQuality: 0.86) else { return }
        preview = image
        photoData = jpeg
    }

    private func save() async {
        busy = true
        defer { busy = false }
        error = await model.completeArtistSetup(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            genres: Array(genres),
            links: links.trimmingCharacters(in: .whitespacesAndNewlines),
            photo: photoData
        )
    }
}
