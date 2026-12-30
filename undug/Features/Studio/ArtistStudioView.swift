import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ArtistStudioView: View {
    @Environment(AppModel.self) private var model
    @State private var showPostFlow = false

    private var artistID: String { model.profile.artistIdentityID ?? "vela-room" }
    private var artist: Artist? { model.artistsByID[artistID] }

    private var mySubmissions: [Submission] {
        model.submissions.filter { $0.artistID == artistID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                studioHeader
                Button {
                    showPostFlow = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Post a song")
                                .font(.headline)
                            Text("Choose a 30-second moment")
                                .font(.footnote)
                                .opacity(0.78)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(Palette.charcoal)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.warmHighlight, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("postSong")

                statsCard
                NavigationLink {
                    ArtistSettingsView()
                } label: {
                    studioRow("Artist profile", subtitle: "Name, photo, bio, and links", icon: "person.crop.square")
                }
                .buttonStyle(.plain)
                submissionsCard
            }
            .padding(20)
            .padding(.bottom, 24)
        }
        .background { UndugBackground() }
        .navigationTitle("Studio")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPostFlow) {
            PostSongFlow()
        }
        .task { await model.refreshArtistWorkspace() }
    }

    private var studioHeader: some View {
        HStack(spacing: 14) {
            Group {
                if let artist, let image = MediaLibrary.artwork(named: artist.artwork) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        Palette.moss.opacity(0.5)
                        Text(AppModel.monogram(artist?.name ?? "Artist"))
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Palette.ivory)
                    }
                }
            }
            .frame(width: 62, height: 62)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(artist?.name ?? model.currentUser?.username ?? "Artist")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(1)
                Text("Your music, your momentum.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .undugGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), glow: 0.35)
    }

    private var statsCard: some View {
        let stats = model.artistStats(for: artistID)
        let pending = mySubmissions.filter { $0.status == .pending }.count
        return VStack(alignment: .leading, spacing: 14) {
            Text("At a glance")
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            HStack(spacing: 8) {
                studioMetric("Followers", value: "\(stats.follows)", icon: "person.2")
                    .accessibilityIdentifier("artistFollowStats")
                studioMetric("Approved", value: "\(stats.tracks.count)", icon: "checkmark.seal")
                studioMetric("In review", value: "\(pending)", icon: "clock")
            }
            if !stats.tracks.isEmpty {
                Divider().overlay(Palette.sage.opacity(0.35))
                ForEach(stats.tracks, id: \.trackID) { row in
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                            Text("Digs \(row.digs) · Skips \(Int((row.skipRate * 100).rounded()))%")
                                .font(.footnote)
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                        Spacer()
                        Image(systemName: "waveform")
                            .foregroundStyle(Palette.sand)
                    }
                    .accessibilityIdentifier("stats-\(row.trackID)")
                }
            }
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
    }

    private func studioMetric(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.sand)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(Palette.ivory)
            Text(title)
                .font(.caption)
                .foregroundStyle(Palette.ivoryMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Palette.charcoalSoft.opacity(0.8), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var submissionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your posts")
                        .font(.headline)
                        .foregroundStyle(Palette.ivory)
                    Text("Every clip stays here while it moves through review.")
                        .font(.footnote)
                        .foregroundStyle(Palette.ivoryMuted)
                }
                Spacer()
                Text("\(mySubmissions.count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Palette.charcoal)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Palette.sand, in: Capsule())
            }
            if mySubmissions.isEmpty {
                Label("Your first song starts here.", systemImage: "waveform.badge.plus")
                    .font(.subheadline)
                    .foregroundStyle(Palette.sand)
                    .padding(.vertical, 8)
            }
            ForEach(mySubmissions) { submission in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: submission.status == .approved ? "checkmark.seal.fill" : "waveform")
                            .foregroundStyle(submission.status == .approved ? Palette.chartreuse : Palette.sand)
                            .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(submission.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                            Text(submission.status.rawValue.capitalized)
                                .font(.footnote)
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                        Spacer()
                        if submission.status == .pending || submission.status == .approved {
                            Button("Withdraw") { model.withdrawSubmission(submission) }
                                .font(.footnote.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                    }
                    if submission.status == .pending {
                        Text("A reviewer will check the clip before it appears in crates.")
                            .font(.caption)
                            .foregroundStyle(Palette.sand)
                            .padding(.leading, 32)
                    }
                }
                .padding(.vertical, 7)
            }
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
    }

    private func studioRow(_ title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Palette.sand)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ivory)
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
    @State private var saving = false
    @State private var uploadingPhoto = false

    private var artist: Artist? {
        model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]
    }

    var body: some View {
        Form {
            Section {
                TextField("Artist name", text: $name)
                    .textInputAutocapitalization(.words)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                TextField("Bio", text: $bio, axis: .vertical)
                    .lineLimit(3...6)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                TextField("Artist links", text: $links)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
            } header: {
                Text("ARTIST PROFILE")
                    .foregroundStyle(Palette.sand)
            }
            Section {
                if let artist, let image = MediaLibrary.artwork(named: artist.artwork) {
                    HStack(spacing: 12) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text("Current artist photo")
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(uploadingPhoto ? "Uploading photo…" : "Choose artist photo", systemImage: "photo")
                }
                .disabled(uploadingPhoto)
                .listRowBackground(Palette.charcoalSoft.opacity(0.82))
            } header: {
                Text("PHOTO")
                    .foregroundStyle(Palette.sand)
            }
            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        if saving { ProgressView().tint(Palette.charcoal) }
                        Text(saving ? "Saving…" : "Save artist profile")
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Palette.charcoal)
                }
                .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .listRowBackground(Palette.warmHighlight)
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(message == "Saved." || message == "Photo saved." ? Palette.chartreuse : Palette.sand)
                        .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background { UndugBackground() }
        .foregroundStyle(Palette.ivory)
        .tint(Palette.warmHighlight)
        .navigationTitle("Artist settings")
        .onAppear {
            name = artist?.name ?? ""
            bio = artist?.bio ?? ""
            links = artist?.links ?? ""
        }
        .onChange(of: photoItem) { _, item in
            Task { await importPhoto(item) }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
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
        uploadingPhoto = true
        defer { uploadingPhoto = false }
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
    @State private var sourceSongURL: URL?
    @State private var croppedClipURL: URL?
    @State private var coverItem: PhotosPickerItem?
    @State private var coverData: Data?
    @State private var coverName = ""
    @State private var title = ""
    @State private var sampleDisclosure = ""
    @State private var hasReleaseDate = false
    @State private var unreleased = true
    @State private var explicit = false
    @State private var releaseDate = Date()
    @State private var rights = false
    @State private var message: String?
    @State private var posting = false
    @State private var posted = false

    private var previewTrackID: String {
        "post-preview-\(croppedClipURL?.lastPathComponent ?? "none")"
    }

    private var previewIsPlaying: Bool {
        model.playback.currentTrackID == previewTrackID && model.playback.isPlaying
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                stepHeader
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        stepBody
                        if posting {
                            HStack(spacing: 10) {
                                ProgressView().tint(Palette.warmHighlight)
                                Text("Uploading your 30-second clip…")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Palette.ivory)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .undugGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous), glow: 0.25)
                        }
                        if posted {
                            Label("Posted for review", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.chartreuse)
                            Text("A reviewer will check it before listeners hear it.")
                                .font(.footnote)
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                        if let message {
                            Text(message)
                                .font(.subheadline)
                                .foregroundStyle(Palette.sand)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("postFlowMessage")
                        }
                    }
                    .padding(.vertical, 2)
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
                    model.playback.stop(resetProgress: true)
                    sourceSongURL = url
                    croppedClipURL = nil
                    cropSource = url
                    message = nil
                    showFilePicker = false
                }, onError: {
                    message = $0
                    showFilePicker = false
                })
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

    private var stepHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(stepTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                Spacer()
                Text("\(step + 1) OF 5")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .tracking(1)
                    .foregroundStyle(Palette.sand)
                    .accessibilityLabel("Step \(step + 1) of 5")
            }
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Palette.chartreuse : Palette.moss.opacity(0.7))
                        .frame(height: 4)
                }
            }
            .accessibilityHidden(true)
        }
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
            Text("Pick a track from Files. You’ll choose the exact 30 seconds listeners hear, and only that clip leaves your phone.")
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showFilePicker = true
            } label: {
                Label(sourceSongURL == nil ? "Choose audio file" : "Choose a different file", systemImage: "doc.badge.plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.sage.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chooseSongFile")
        case 1:
            if croppedClipURL != nil {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.title2)
                            .foregroundStyle(Palette.chartreuse)
                            .frame(width: 48, height: 48)
                            .background(Palette.moss.opacity(0.38), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Your clip is ready")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                            Text(sourceSongURL?.lastPathComponent ?? "Audio file")
                                .font(.footnote)
                                .foregroundStyle(Palette.ivoryMuted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Text("0:30")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(Palette.sand)
                    }
                    HStack(spacing: 10) {
                        Button {
                            previewPlayback()
                        } label: {
                            Label(previewIsPlaying ? "Pause clip" : "Test playback", systemImage: previewIsPlaying ? "pause.fill" : "play.fill")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.warmHighlight)
                        Button {
                            guard let sourceSongURL else { return }
                            model.playback.stop(resetProgress: true)
                            cropSource = sourceSongURL
                        } label: {
                            Label("Adjust cut", systemImage: "scissors")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(Palette.sand)
                        .disabled(sourceSongURL == nil)
                    }
                }
                .padding(16)
                .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.32)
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
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Track title")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                    TextField("Name this track", text: $title)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("postTrackTitle")
                }
                Toggle("This song is unreleased", isOn: $unreleased)
                    .tint(Palette.chartreuse)
                Toggle("Add a release date", isOn: $hasReleaseDate)
                    .tint(Palette.chartreuse)
                if hasReleaseDate {
                    DatePicker("Date", selection: $releaseDate, displayedComponents: .date)
                        .tint(Palette.warmHighlight)
                }
                Toggle("Explicit content", isOn: $explicit)
                    .tint(Palette.chartreuse)
            }
        default:
            VStack(alignment: .leading, spacing: 12) {
                TallSleeveView(
                    sleeve: previewSleeve,
                    title: title.isEmpty ? "Untitled" : title,
                    artistName: artistName,
                    genre: previewGenre,
                    releaseLabel: hasReleaseDate ? ReleaseLabel.text(for: ReleaseLabel.stamp(releaseDate)) : nil,
                    explicit: explicit,
                    progress: model.playback.currentTrackID == previewTrackID ? model.playback.progress : 0,
                    isPlaying: previewIsPlaying,
                    vinylReveal: 0.2,
                    stampOpacity: 0,
                    showsChrome: true,
                    scrubEnabled: false
                )
                .frame(height: 420)
                Button(previewIsPlaying ? "Pause clip" : "Play clip") {
                    previewPlayback()
                }
                .frame(minHeight: 44)
                .foregroundStyle(Palette.warmHighlight)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sample disclosure")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                    Text("List any samples or interpolation, or enter “None”.")
                        .font(.footnote)
                        .foregroundStyle(Palette.ivoryMuted)
                    TextField("None or describe the sample", text: $sampleDisclosure, axis: .vertical)
                        .lineLimit(3...5)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("sampleDisclosure")
                }
                Toggle("I own or have permission for this recording and art.", isOn: $rights)
                    .tint(Palette.chartreuse)
                    .accessibilityIdentifier("rightsAttestation")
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
        case 4: return rights && croppedClipURL != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sampleDisclosure.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
            id: previewTrackID,
            artistId: model.profile.artistIdentityID ?? "preview",
            title: title.isEmpty ? "Preview" : title,
            primaryGenre: previewGenre,
            secondaryGenre: nil,
            descriptors: [],
            explicit: explicit,
            unreleased: unreleased,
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
        model.playback.stop(resetProgress: true)
        posted = false
        step = 0
        sourceSongURL = nil
        croppedClipURL = nil
        coverData = nil
        coverName = ""
        title = ""
        sampleDisclosure = ""
        rights = false
        unreleased = true
        explicit = false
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
                    "explicit": explicit ? "true" : "false",
                    "unreleased": unreleased ? "true" : "false",
                    "plannedReleaseDate": hasReleaseDate ? ReleaseLabel.stamp(releaseDate) : "",
                    "bio": artist?.bio ?? "",
                    "rightsAttested": "true",
                    "contributors": artist?.name ?? "Artist",
                    "sampleDisclosure": sampleDisclosure.trimmingCharacters(in: .whitespacesAndNewlines),
                    "excerptStartSeconds": "0"
                ],
                clip: clipData,
                cover: coverData,
                profilePhoto: nil
            )
            await model.refreshArtistWorkspace()
            model.playback.stop(resetProgress: true)
            posted = true
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}
