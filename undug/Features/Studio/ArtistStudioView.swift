import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ArtistStudioView: View {
    @Environment(AppModel.self) private var model
    @State private var showPostFlow = false

    private var artistID: String { model.profile.artistIdentityID ?? "vela-room" }

    private var mySubmissions: [Submission] {
        model.submissions.filter { $0.artistID == artistID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button {
                    showPostFlow = true
                } label: {
                    Text("Post a song")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Palette.warmHighlight, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(Palette.charcoal)
                }
                .accessibilityIdentifier("postSong")

                NavigationLink {
                    ArtistSettingsView()
                } label: {
                    studioRow("Artist settings", subtitle: "Name, photo, bio, links")
                }

                statsCard
                submissionsCard
            }
            .padding(22)
        }
        .background { UndugBackground() }
        .navigationTitle("Studio")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPostFlow) {
            PostSongFlow()
        }
        .task { await model.refreshArtistWorkspace() }
    }

    private var statsCard: some View {
        let stats = model.artistStats(for: artistID)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Stats")
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            Text("Follows \(stats.follows)")
                .foregroundStyle(Palette.ivoryMuted)
                .accessibilityIdentifier("artistFollowStats")
            if stats.tracks.isEmpty {
                Text("No approved tracks yet.")
                    .foregroundStyle(Palette.ivoryMuted)
            }
            ForEach(stats.tracks, id: \.trackID) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).foregroundStyle(Palette.ivory)
                    Text("Digs \(row.digs) · Skips \(Int((row.skipRate * 100).rounded()))%")
                        .font(.footnote)
                        .foregroundStyle(Palette.ivoryMuted)
                }
                .accessibilityIdentifier("stats-\(row.trackID)")
            }
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
    }

    private var submissionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Posts")
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            if mySubmissions.isEmpty {
                Text("Nothing posted yet.")
                    .foregroundStyle(Palette.ivoryMuted)
            }
            ForEach(mySubmissions) { submission in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(submission.title).foregroundStyle(Palette.ivory)
                        Text(submission.status.rawValue)
                            .font(.footnote)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                    Spacer()
                    if submission.status == .pending || submission.status == .approved {
                        Button("Withdraw") { model.withdrawSubmission(submission) }
                            .font(.footnote)
                    }
                }
            }
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
    }

    private func studioRow(_ title: String, subtitle: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Palette.ivory)
                Text(subtitle).font(.footnote).foregroundStyle(Palette.ivoryMuted)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Palette.ivoryMuted)
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
    }
}

struct ArtistSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var bio = ""
    @State private var links = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var message: String?

    private var artist: Artist? {
        model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]
    }

    var body: some View {
        Form {
            Section("Artist") {
                TextField("Artist name", text: $name)
                TextField("Bio", text: $bio, axis: .vertical)
                TextField("Links", text: $links)
                    .textInputAutocapitalization(.never)
            }
            Section("Photo") {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text("Choose photo")
                }
            }
            Section {
                Button("Save") { Task { await save() } }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
        }
        .scrollContentBackground(.hidden)
        .background { UndugBackground() }
        .navigationTitle("Artist settings")
        .onAppear {
            name = artist?.name ?? ""
            bio = artist?.bio ?? ""
        }
        .onChange(of: photoItem) { _, item in
            Task { await importPhoto(item) }
        }
    }

    private func save() async {
        do {
            try await APIClient.shared.updateArtistProfile(bio: bio, name: name, links: links)
            await model.refreshRemoteCatalog()
            message = "Saved."
        } catch {
            message = error.localizedDescription
        }
    }

    private func importPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = image.jpegData(compressionQuality: 0.86) else { return }
        do {
            try await APIClient.shared.uploadArtistPhoto(jpeg)
            await model.refreshRemoteCatalog()
            message = "Photo saved."
        } catch {
            message = error.localizedDescription
        }
    }
}

struct PostSongFlow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var embedded = false

    @State private var step = 0
    @State private var showFilePicker = false
    @State private var cropSource: URL?
    @State private var croppedClipURL: URL?
    @State private var coverItem: PhotosPickerItem?
    @State private var coverData: Data?
    @State private var coverName = ""
    @State private var title = ""
    @State private var hasReleaseDate = false
    @State private var releaseDate = Date()
    @State private var rights = false
    @State private var message: String?
    @State private var posting = false
    @State private var posted = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text(stepTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                stepBody
                Spacer()
                if posting {
                    ProgressView("Posting clip…")
                        .tint(Palette.warmHighlight)
                        .foregroundStyle(Palette.ivory)
                }
                if posted {
                    Text("Posted. A reviewer will check it before listeners hear it.")
                        .foregroundStyle(Palette.chartreuse)
                }
                if let message {
                    Text(message).foregroundStyle(Palette.sand)
                }
                HStack {
                    if step > 0 && !posted {
                        Button("Back") { step -= 1 }
                    }
                    Spacer()
                    if posted {
                        Button("Done") { resetFlow() }
                    } else {
                        Button(step == 4 ? (posting ? "Posting…" : "Post") : "Continue") {
                            Task { await advance() }
                        }
                        .disabled(!canContinue || posting)
                        .accessibilityIdentifier("postFlowContinue")
                    }
                }
            }
            .padding(22)
            .background { UndugBackground() }
            .navigationTitle("Post a song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
            }
            .sheet(isPresented: $showFilePicker) {
                SongFilePicker(onPick: { url in
                    cropSource = url
                    showFilePicker = false
                }, onError: { message = $0 })
            }
            .sheet(isPresented: Binding(
                get: { cropSource != nil },
                set: { if !$0 { cropSource = nil } }
            )) {
                if let cropSource {
                    ClipCropView(sourceURL: cropSource) { url, _ in
                        croppedClipURL = url
                        self.cropSource = nil
                    }
                }
            }
            .onChange(of: coverItem) { _, item in
                Task { await importCover(item) }
            }
        }
        .accessibilityIdentifier("postSongFlow")
    }

    private var stepTitle: String {
        switch step {
        case 0: return "Pick the song"
        case 1: return "Choose the 30 seconds"
        case 2: return "Cover"
        case 3: return "Title"
        default: return "Preview"
        }
    }

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case 0:
            Text("Choose a song from Files. The full file stays on this device.")
                .foregroundStyle(Palette.ivoryMuted)
            Button(croppedClipURL == nil ? "Choose song" : "Choose a different song") {
                showFilePicker = true
            }
            .accessibilityIdentifier("chooseSongFile")
        case 1:
            if croppedClipURL != nil {
                Text("30-second clip ready. Only this clip uploads.")
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                Text("Crop a 30-second window after you pick a song.")
                    .foregroundStyle(Palette.ivoryMuted)
                Button("Crop clip") { showFilePicker = true }
            }
        case 2:
            Text("Optional. If you skip this, the sleeve uses your profile photo.")
                .foregroundStyle(Palette.ivoryMuted)
            PhotosPicker(selection: $coverItem, matching: .images) {
                Text(coverData == nil ? "Choose cover" : "Replace cover")
            }
        case 3:
            TextField("Title", text: $title)
                .textFieldStyle(.roundedBorder)
            Toggle("Release date", isOn: $hasReleaseDate)
            if hasReleaseDate {
                DatePicker("Date", selection: $releaseDate, displayedComponents: .date)
            }
        default:
            VStack(alignment: .leading, spacing: 12) {
                TallSleeveView(
                    sleeve: previewSleeve,
                    title: title.isEmpty ? "Untitled" : title,
                    artistName: artistName,
                    genre: previewGenre,
                    releaseLabel: hasReleaseDate ? ReleaseLabel.text(for: ReleaseLabel.stamp(releaseDate)) : nil,
                    explicit: false,
                    progress: model.playback.currentTrackID == "post-preview" ? model.playback.progress : 0,
                    isPlaying: model.playback.currentTrackID == "post-preview" && model.playback.isPlaying,
                    vinylReveal: 0.2,
                    stampOpacity: 0,
                    showsChrome: true,
                    scrubEnabled: false
                )
                .frame(height: 420)
                Button(model.playback.isPlaying && model.playback.currentTrackID == "post-preview" ? "Pause clip" : "Play clip") {
                    previewPlayback()
                }
                .foregroundStyle(Palette.warmHighlight)
                Toggle("I own or have permission for this recording and art.", isOn: $rights)
            }
        }
    }

    private var artistName: String {
        model.artistsByID[model.profile.artistIdentityID ?? ""]?.name ?? model.currentUser?.username ?? "Artist"
    }

    private var previewGenre: String {
        model.artistsByID[model.profile.artistIdentityID ?? ""]?.genres.first ?? Genre.rap.rawValue
    }

    private var previewSleeve: SleeveArt {
        let artist = model.artistsByID[model.profile.artistIdentityID ?? ""]
        return SleeveChoice.art(
            coverName: coverName.isEmpty ? nil : coverName,
            coverAvailable: !coverName.isEmpty,
            profileName: artist?.artwork,
            profileAvailable: artist.flatMap { MediaLibrary.artwork(named: $0.artwork) } != nil,
            seed: title,
            monogram: AppModel.monogram(artistName)
        )
    }

    private var canContinue: Bool {
        switch step {
        case 0, 1: return croppedClipURL != nil
        case 3: return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case 4: return rights && croppedClipURL != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return true
        }
    }

    private func advance() async {
        if step < 4 {
            if step == 0, croppedClipURL == nil {
                showFilePicker = true
                return
            }
            step += 1
            return
        }
        await post()
    }

    private func importCover(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        let jpeg = image.jpegData(compressionQuality: 0.86)
        coverData = jpeg
        let name = "cover-\(UUID().uuidString).jpg"
        if let jpeg {
            try? jpeg.write(to: MediaLibrary.documentsDirectory().appendingPathComponent(name), options: .atomic)
            coverName = name
        }
    }

    private func previewPlayback() {
        guard let croppedClipURL else { return }
        let track = Track(
            id: "post-preview",
            artistId: model.profile.artistIdentityID ?? "preview",
            title: title.isEmpty ? "Preview" : title,
            primaryGenre: previewGenre,
            secondaryGenre: nil,
            descriptors: [],
            explicit: false,
            unreleased: true,
            plannedReleaseDate: hasReleaseDate ? ReleaseLabel.stamp(releaseDate) : nil,
            releaseURL: nil,
            clip: croppedClipURL.lastPathComponent,
            durationSeconds: 30,
            status: .approved,
            territories: ["US"],
            excerptStartSeconds: 0
        )
        if model.playback.currentTrackID == track.id {
            model.togglePlayback()
        } else {
            model.play(track)
        }
    }

    private func resetFlow() {
        posted = false
        step = 0
        croppedClipURL = nil
        coverData = nil
        coverName = ""
        title = ""
        rights = false
        message = nil
        if !embedded { dismiss() }
    }

    private func post() async {
        guard let croppedClipURL, let clipData = try? Data(contentsOf: croppedClipURL) else {
            message = "Crop a 30-second clip first."
            return
        }
        posting = true
        defer { posting = false }
        let artist = model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]
        do {
            try await APIClient.shared.submitClip(
                fields: [
                    "title": title,
                    "primaryGenre": artist?.genres.first ?? Genre.rap.rawValue,
                    "secondaryGenre": "",
                    "descriptors": "",
                    "explicit": "false",
                    "unreleased": (!hasReleaseDate || releaseDate > Date()) ? "true" : "false",
                    "plannedReleaseDate": hasReleaseDate ? ReleaseLabel.stamp(releaseDate) : "",
                    "bio": artist?.bio ?? "",
                    "rightsAttested": "true",
                    "contributors": artist?.name ?? "Artist",
                    "sampleDisclosure": "None",
                    "excerptStartSeconds": "0"
                ],
                clip: clipData,
                cover: coverData,
                profilePhoto: nil
            )
            await model.refreshArtistWorkspace()
            posted = true
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}
