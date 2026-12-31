import PhotosUI
import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ArtistStudioView: View {
    @Environment(AppModel.self) private var model
    @State private var showPostFlow = ProcessInfo.processInfo.arguments.contains("-undugPostSongFlow")
    @State private var submissionToWithdraw: Submission?
    @State private var withdrawingSubmissionID: String?
    @State private var withdrawalError: String?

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
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPostFlow) {
            PostSongFlow()
        }
        .alert("Withdraw song?", isPresented: Binding(
            get: { submissionToWithdraw != nil },
            set: { if !$0 { submissionToWithdraw = nil } }
        )) {
            Button("Cancel", role: .cancel) { submissionToWithdraw = nil }
            Button("Withdraw", role: .destructive) {
                guard let submission = submissionToWithdraw else { return }
                submissionToWithdraw = nil
                withdrawalError = nil
                withdrawingSubmissionID = submission.id
                Task {
                    do {
                        try await model.withdrawSubmission(submission)
                    } catch {
                        withdrawalError = error.localizedDescription
                    }
                    withdrawingSubmissionID = nil
                }
            }
        } message: {
            if let submissionToWithdraw {
                Text("Withdraw “\(submissionToWithdraw.title)” and remove its audio from Undug? You’ll need to post it again to submit it later.")
            } else {
                Text("This removes the song and its audio from Undug.")
            }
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
            if let withdrawalError {
                Text("Couldn’t withdraw the song: \(withdrawalError)")
                    .font(.footnote)
                    .foregroundStyle(Palette.sand)
                    .fixedSize(horizontal: false, vertical: true)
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
                            Button(withdrawingSubmissionID == submission.id ? "Removing…" : "Withdraw") {
                                submissionToWithdraw = submission
                            }
                                .font(.footnote.weight(.semibold))
                                .frame(minHeight: 44)
                                .disabled(withdrawingSubmissionID == submission.id)
                        }
                    }
                    if submission.status == .rejected, let note = submission.reviewerNote, !note.isEmpty {
                        Text("Reviewer feedback").font(.caption.bold()).foregroundStyle(Palette.sand)
                        Text(note).font(.subheadline).foregroundStyle(Palette.ivory)
                        Text("Make the changes and submit a new clip for review.")
                            .font(.caption).foregroundStyle(Palette.ivoryMuted)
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
    @State private var genres: Set<Genre> = []
    @State private var city = ""
    @State private var links = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var message: String?
    @State private var saving = false
    @State private var uploadingPhoto = false
    @State private var backgroundItem: PhotosPickerItem?

    private var artist: Artist? {
        model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]
    }

    var body: some View {
        Form {
            Section {
                TextField("Artist name", text: $name)
                    .textInputAutocapitalization(.words)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                TextField("City or hometown", text: $city)
                    TextField("Bio", text: $bio, axis: .vertical)
                    .lineLimit(3...6)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                TextField("Artist profile link (https://)", text: $links)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
            } header: {
                Text("ARTIST PROFILE")
                    .foregroundStyle(Palette.sand)
            }
            Section {
                ForEach(Genre.allCases) { genre in
                    Toggle(genre.title, isOn: Binding(get: { genres.contains(genre) }, set: { selected in
                        if selected { genres.insert(genre) } else { genres.remove(genre) }
                    }))
                }
            } header: { Text("Genres") }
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
                if let artist, !artist.artwork.isEmpty {
                    Button("Remove artist photo", role: .destructive) {
                        Task { await importPhoto(nil) }
                    }.disabled(uploadingPhoto)
                }
            } header: {
                Text("PHOTO")
                    .foregroundStyle(Palette.sand)
            }
            Section("Artist background") {
                if let path = artist?.backgroundURL {
                    AsyncImage(url: URL(string: path)) { image in
                        image.resizable().scaledToFit()
                    } placeholder: { ProgressView() }.frame(height: 88)
                    Button("Remove background", role: .destructive) { Task { await saveBackground(nil) } }
                }
                PhotosPicker("Choose square background", selection: $backgroundItem, matching: .images)
            }.disabled(uploadingPhoto)
            .squareCrop($backgroundItem, avatar: false) { jpeg in Task { await saveBackground(jpeg) } }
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
            city = artist?.city ?? ""
            genres = Set((artist?.genres ?? []).compactMap(Genre.init(rawValue:)))
        }
        .squareCrop($photoItem) { jpeg in
            Task { await importPhoto(jpeg) }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            try await APIClient.shared.updateArtistProfile(city: city, bio: bio, name: name, links: links, genres: genres.map(\.rawValue).sorted())
            await model.refreshRemoteCatalog()
            message = "Saved."
        } catch {
            message = error.localizedDescription
        }
    }

    private func saveBackground(_ jpeg: Data?) async {
        uploadingPhoto = true
        defer { uploadingPhoto = false }
        do {
            try await APIClient.shared.updateArtistBackground(jpeg)
            await model.refreshRemoteCatalog()
            message = "Saved."
        } catch { message = error.localizedDescription }
    }

    private func importPhoto(_ jpeg: Data?) async {
        uploadingPhoto = true
        defer { uploadingPhoto = false }
        do {
            if let jpeg { try await APIClient.shared.uploadArtistPhoto(jpeg) }
            else { try await APIClient.shared.removePhoto(artist: true) }
            await model.refreshRemoteCatalog()
            message = jpeg == nil ? "Photo removed." : "Photo saved."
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
    @State private var primary = ""
    @State private var secondary = ""
    @State private var descriptors = ""
    @State private var credits = ""
    @State private var releaseLink = ""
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
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.sand)
                            .frame(minWidth: 64, minHeight: 48)
                    }
                    Spacer()
                    if posted {
                        Button("Done") { resetFlow() }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Palette.charcoal)
                            .padding(.horizontal, 22)
                            .frame(minHeight: 48)
                            .background(Palette.warmHighlight, in: Capsule())
                    } else {
                        Button(step == 4 ? (posting ? "Posting…" : "Post") : "Continue") {
                            Task { await advance() }
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Palette.charcoal)
                        .padding(.horizontal, 22)
                        .frame(minHeight: 48)
                        .background(Palette.warmHighlight, in: Capsule())
                        .disabled(!canContinue || posting)
                        .opacity(!canContinue || posting ? 0.52 : 1)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("postFlowContinue")
                    }
                }
            }
            .padding(22)
            .background { UndugBackground() }
            .navigationTitle("Post a song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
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
            .squareCrop($coverItem, avatar: false) { jpeg in
                importCover(jpeg)
            }
        }
        .accessibilityIdentifier("postSongFlow")
    }

    private var stepHeader: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("STEP \(step + 1)")
                    .font(.caption.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(Palette.sand)
                Spacer()
                Text("\(step + 1) / 5")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Palette.ivoryMuted)
                    .accessibilityLabel("Step \(step + 1) of 5")
            }
            Text(stepTitle)
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ivory)
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(index < step ? Palette.chartreuse : (index == step ? Palette.warmHighlight : Palette.moss.opacity(0.72)))
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
            .padding(.top, 2)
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
            if let sourceSongURL {
                audioFilePreview(sourceSongURL)
            }
        case 1:
            if let croppedClipURL {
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
                    AudioWaveformThumbnail(url: croppedClipURL)
                        .frame(height: 34)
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
                .background(Palette.charcoalSoft.opacity(0.76), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Text("Crop a 30-second window after you pick a song.")
                    .foregroundStyle(Palette.ivoryMuted)
                Button("Crop clip") { showFilePicker = true }
            }
        case 2:
            VStack(alignment: .leading, spacing: 14) {
                Text("Add artwork for your sleeve. If you skip this, we’ll use your artist photo.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let coverData, let image = UIImage(data: coverData) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Palette.charcoalSoft
                            VStack(spacing: 9) {
                                Image(systemName: "square.stack")
                                    .font(.system(size: 30, weight: .light))
                                    .foregroundStyle(Palette.sand)
                                Text("Your cover preview")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Palette.ivoryMuted)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 224)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                if !coverName.isEmpty {
                    Text(coverName)
                        .font(.caption)
                        .foregroundStyle(Palette.ivoryMuted)
                        .lineLimit(1)
                }
                HStack(spacing: 10) {
                    PhotosPicker(selection: $coverItem, matching: .images) {
                        Label(coverData == nil ? "Choose cover" : "Replace cover", systemImage: "photo")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.charcoal)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Palette.warmHighlight, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if coverData != nil {
                        Button {
                            coverData = nil
                            coverName = ""
                            coverItem = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.sand)
                                .frame(width: 48, height: 48)
                                .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove cover")
                    }
                }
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
                Picker("Genre", selection: $primary) {
                    Text("Artist default (\(model.artistsByID[model.profile.artistIdentityID ?? ""]?.genres.first ?? "rap"))").tag("")
                    ForEach(Genre.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Secondary genre", selection: $secondary) {
                    Text("None").tag("")
                    ForEach(Genre.allCases.filter { $0.rawValue != previewGenre }) { Text($0.title).tag($0.rawValue) }
                }
                .onChange(of: primary) { _, _ in if secondary == previewGenre { secondary = "" } }
                TextField("Sound tags, separated by commas", text: $descriptors)
                TextField("Contributors (defaults to artist name)", text: $credits)
                Toggle("This song is unreleased", isOn: $unreleased)
                    .tint(Palette.chartreuse)
                if !unreleased {
                    TextField("Release link (https://)", text: $releaseLink)
                        .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                }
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

    private func audioFilePreview(_ url: URL) -> some View {
        StudioAudioFilePreview(url: url)
    }

    private var previewGenre: String {
        if !primary.isEmpty { return primary }
        return model.artistsByID[model.profile.artistIdentityID ?? ""]?.genres.first ?? Genre.rap.rawValue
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

    private func importCover(_ jpeg: Data?) {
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
        releaseLink = ""
        primary = ""; secondary = ""; descriptors = ""; credits = ""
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
                    "primaryGenre": previewGenre,
                    "releaseURL": unreleased ? "" : releaseLink,
                    "secondaryGenre": secondary,
                    "descriptors": descriptors,
                    "explicit": explicit ? "true" : "false",
                    "unreleased": unreleased ? "true" : "false",
                    "plannedReleaseDate": hasReleaseDate ? ReleaseLabel.stamp(releaseDate) : "",
                    "bio": artist?.bio ?? "",
                    "rightsAttested": "true",
                    "contributors": credits.isEmpty ? (artist?.name ?? "Artist") : credits,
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

private struct StudioAudioFilePreview: View {
    let url: URL
    @State private var player: AVAudioPlayer?
    @State private var isPlaying = false
    @State private var errorMessage: String?
    @State private var timer: Timer?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "waveform")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.chartreuse)
                    .frame(width: 46, height: 46)
                    .background(Palette.moss.opacity(0.42), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Selected audio")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.sand)
                    Text(url.lastPathComponent)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(url.pathExtension.uppercased()) · \(audioFileSize)")
                        .font(.caption)
                        .foregroundStyle(Palette.ivoryMuted)
                }
                Spacer(minLength: 0)
                Button(action: togglePlayback) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Palette.charcoal)
                        .frame(width: 38, height: 38)
                        .background(Palette.warmHighlight, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause selected audio" : "Preview selected audio")
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Palette.sand)
            }
        }
        .padding(14)
        .background(Palette.charcoalSoft.opacity(0.76), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onDisappear { stopPlayback() }
    }

    private var audioFileSize: String {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return "Audio file" }
        return ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)
    }

    private func togglePlayback() {
        if isPlaying {
            stopPlayback()
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let audio = try AVAudioPlayer(contentsOf: url)
            guard audio.prepareToPlay(), audio.play() else {
                errorMessage = "Could not start audio playback."
                return
            }
            player = audio
            errorMessage = nil
            isPlaying = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                guard let player, !player.isPlaying else { return }
                stopPlayback()
            }
        } catch {
            errorMessage = "Could not open this audio file. Try another file."
        }
    }

    private func stopPlayback() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
        isPlaying = false
    }
}

private struct AudioWaveformThumbnail: View {
    var url: URL
    @State private var samples = Array(repeating: CGFloat(0.18), count: 48)

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let slotWidth = size.width / CGFloat(max(samples.count, 1))
                for index in samples.indices {
                    let height = max(4, samples[index] * size.height)
                    let rect = CGRect(
                        x: CGFloat(index) * slotWidth + slotWidth * 0.22,
                        y: (size.height - height) / 2,
                        width: max(1.5, slotWidth * 0.56),
                        height: height
                    )
                    let color = index % 8 == 0 ? Palette.chartreuse : Palette.sage.opacity(0.84)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .task(id: url) { samples = await loadSamples() }
        .accessibilityHidden(true)
    }

    private func loadSamples() async -> [CGFloat] {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return samples }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ])
        guard reader.canAdd(output) else { return samples }
        reader.add(output)
        reader.startReading()
        var peaks: [CGFloat] = []
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            let length = CMBlockBufferGetDataLength(block)
            let count = length / MemoryLayout<Int16>.size
            guard count > 0 else { continue }
            var data = Data(count: length)
            let copyStatus = data.withUnsafeMutableBytes { bytes in
                guard let base = bytes.baseAddress else { return OSStatus(-1) }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
            }
            guard copyStatus == noErr else { continue }
            data.withUnsafeBytes { bytes in
                let pcm = bytes.bindMemory(to: Int16.self)
                let stride = max(1, count / 16)
                for start in Swift.stride(from: 0, to: count, by: stride) {
                    var peak: Int32 = 0
                    for index in start..<min(count, start + stride) {
                        peak = max(peak, abs(Int32(pcm[index])))
                    }
                    peaks.append(CGFloat(peak) / CGFloat(Int16.max))
                }
            }
        }
        guard !peaks.isEmpty else { return samples }
        let bucket = max(1, peaks.count / samples.count)
        let compressed = stride(from: 0, to: peaks.count, by: bucket).prefix(samples.count).map { start in
            max(0.14, peaks[start..<min(peaks.count, start + bucket)].max() ?? 0.14)
        }
        return compressed.count == samples.count ? compressed : samples
    }
}
