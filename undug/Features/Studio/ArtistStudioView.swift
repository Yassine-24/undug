import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ArtistStudioView: View {
    @Environment(AppModel.self) private var model
    @State private var title = ""
    @State private var bio = ""
    @State private var primary: Genre = .rap
    @State private var secondary: Genre?
    @State private var descriptors: Set<String> = []
    @State private var explicit = false
    @State private var unreleased = true
    @State private var hasReleaseDate = false
    @State private var releaseDate = Date()
    @State private var coverItem: PhotosPickerItem?
    @State private var contributors = ""
    @State private var samples = "None"
    @State private var rights = false
    @State private var clipName = "vela-room-small-room.m4a"
    @State private var artworkName = ""
    @State private var profilePhotoName = ""
    @State private var excerptStart = 0.0
    @State private var previewPlayerNote = "Choose the catchiest part. The clip starts here."
    @State private var releaseTrackID = ""
    @State private var releaseURL = ""
    @State private var message: String?

    private let descriptorOptions = ["melodic", "atmospheric", "bass-heavy"]

    private var mySubmissions: [Submission] {
        model.submissions.filter { $0.artistID == (model.profile.artistIdentityID ?? "vela-room") }
    }

    var body: some View {
        Form {
            Section("Profile") {
                Text("Invited artist studio. Sample identity: Vela Room.")
                TextField("Short bio", text: $bio, axis: .vertical)
                Picker("Profile photo", selection: $profilePhotoName) {
                    Text("None").tag("")
                    Text("Mira Vale photo").tag("mira-vale-profile.jpg")
                    Text("Lumen Grey photo").tag("lumen-grey-profile.jpg")
                    Text("Copper Hour photo").tag("copper-hour-profile.jpg")
                }
                Text("Optional. Used on the sleeve when a track has no cover.")
                    .font(.footnote)
            }

            Section("Cover for this track") {
                Text("Upload a cover for the track you are submitting. Each track can have its own image.")
                    .font(.footnote)
                PhotosPicker(selection: $coverItem, matching: .images) {
                    Label(artworkName.isEmpty ? "Upload cover image" : "Replace cover image", systemImage: "photo")
                }
                .accessibilityIdentifier("uploadTrackCover")
                if !artworkName.isEmpty {
                    SleeveImage(artworkName: artworkName, cornerRadius: 12, monogram: "CV")
                        .frame(width: 92, height: 92)
                    Button("Remove cover", role: .destructive) {
                        artworkName = ""
                        coverItem = nil
                    }
                }
                Picker("Or use a sample cover", selection: $artworkName) {
                    Text("None").tag("")
                    Text("Second Floor Static").tag("mira-vale-second-floor-static-cover.jpg")
                    Text("Unhurried").tag("copper-hour-unhurried-cover.jpg")
                    Text("After Hours Key").tag("lumen-grey-after-hours-key-cover.jpg")
                }
                Text(artworkName.isEmpty
                     ? "No cover yet. The sleeve will use your profile photo, or the undug placeholder if you have not added one."
                     : "This cover is saved with this track only.")
                    .font(.footnote)
            }

            Section("Release date") {
                Toggle("Unreleased / no date", isOn: Binding(
                    get: { !hasReleaseDate },
                    set: { noDate in
                        hasReleaseDate = !noDate
                        unreleased = noDate || releaseDate > Date()
                    }
                ))
                if hasReleaseDate {
                    DatePicker("Release date", selection: $releaseDate, displayedComponents: .date)
                        .onChange(of: releaseDate) { _, next in
                            unreleased = next > Date()
                        }
                }
                Text("Leave this off if the track has no date. Listeners see nothing on the card until you add one.")
                    .font(.footnote)
            }

            Section("Excerpt") {
                Text("Pilot clips are about 30 seconds. Sample data uses generated placeholder audio, never streaming-service files.")
                    .font(.footnote)
                Picker("Placeholder clip", selection: $clipName) {
                    Text("Small Room").tag("vela-room-small-room.m4a")
                    Text("First Crowd").tag("vela-room-first-crowd.m4a")
                    Text("Porch Light Cipher").tag("mira-vale-porch-light-cipher.m4a")
                }
                Text(previewPlayerNote)
                    .font(.footnote)
                Slider(value: $excerptStart, in: 0...18, step: 0.5)
                    .accessibilityLabel("Excerpt start")
                    .accessibilityValue("\(Int(excerptStart)) seconds")
                Text("Starts at \(excerptStart, specifier: "%.1f")s")
                    .font(.footnote)
                Button("Preview from this point") {
                    previewClip()
                }
            }

            Section("Sleeve preview") {
                sleevePreview
                if artworkName.isEmpty && profilePhotoName.isEmpty {
                    Text("Add a cover or profile photo so your sleeve stands out.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text(previewCaption)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Metadata") {
                TextField("Track title", text: $title)
                Picker("Primary genre", selection: $primary) {
                    ForEach(Genre.allCases) { genre in
                        Text(genre.title).tag(genre)
                    }
                }
                Picker("Second genre", selection: $secondary) {
                    Text("None").tag(Optional<Genre>.none)
                    ForEach(Genre.allCases) { genre in
                        Text(genre.title).tag(Optional(genre))
                    }
                }
                ForEach(descriptorOptions, id: \.self) { tag in
                    Toggle(tag, isOn: Binding(
                        get: { descriptors.contains(tag) },
                        set: { on in
                            if on {
                                if descriptors.count < 2 { descriptors.insert(tag) }
                            } else {
                                descriptors.remove(tag)
                            }
                        }
                    ))
                }
                Toggle("Explicit language", isOn: $explicit)
            }

            Section("Rights attestation") {
                TextField("Contributors", text: $contributors)
                TextField("Samples, leased beats, remixes, covers", text: $samples)
                Toggle("I own or have permission for the recording, composition, lyrics, and art, and I grant undug hosting, conversion, delivery, replay, and display for the pilot territories.", isOn: $rights)
            }

            Section {
                Button("Submit for review") {
                    submit()
                }
                .disabled(!canSubmit)
                if let message {
                    Text(message)
                }
            }

            Section("Listener stats") {
                let stats = model.artistStats(for: model.profile.artistIdentityID ?? "vela-room")
                Text("Follows: \(stats.follows)")
                    .accessibilityIdentifier("artistFollowStats")
                if stats.tracks.isEmpty {
                    Text("No approved tracks yet.")
                }
                ForEach(stats.tracks, id: \.trackID) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.title).font(.headline)
                        Text("Digs \(row.digs) · Skip rate \(Int((row.skipRate * 100).rounded()))% · Starts \(row.starts)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("stats-\(row.trackID)")
                }
            }

            Section("Review status") {
                if mySubmissions.isEmpty {
                    Text("No submissions yet.")
                }
                ForEach(mySubmissions) { submission in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(submission.title).font(.headline)
                        Text(submission.status.rawValue)
                        if let note = submission.reviewerNote, !note.isEmpty {
                            Text(note).font(.footnote)
                        }
                        if submission.status == .pending || submission.status == .approved {
                            Button("Withdraw", role: .destructive) {
                                model.withdrawSubmission(submission)
                            }
                        }
                    }
                }
            }

            Section("Add release link") {
                TextField("Approved track id", text: $releaseTrackID)
                TextField("https://", text: $releaseURL)
                Button("Submit link for the existing track") {
                    guard releaseURL.hasPrefix("https://") else {
                        message = "Release links must be HTTPS."
                        return
                    }
                    model.addReleaseLink(trackID: releaseTrackID, url: releaseURL)
                    message = "Release link saved. Listeners who kept the clip will see it after review in a hosted build; the local pilot applies it immediately."
                }
            }
        }
        .navigationTitle("Artist studio")
        .onAppear {
            if bio.isEmpty {
                bio = model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]?.bio ?? ""
            }
            if profilePhotoName.isEmpty {
                profilePhotoName = model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]?.artwork ?? ""
            }
        }
        .onChange(of: coverItem) { _, item in
            Task { await importCover(item) }
        }
    }

    private func importCover(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = image.jpegData(compressionQuality: 0.86) else { return }
        let name = "cover-\(UUID().uuidString).jpg"
        let url = MediaLibrary.documentsDirectory().appendingPathComponent(name)
        do {
            try jpeg.write(to: url, options: .atomic)
            artworkName = name
        } catch {
            message = "That cover could not be saved."
        }
    }

    private var previewSleeve: SleeveArt {
        let name = model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]?.name ?? "Vela Room"
        let monogram = AppModel.monogram(name)
        if !artworkName.isEmpty {
            return SleeveArt(fill: .image(artworkName), seed: artworkName, monogram: monogram, profileStyled: false)
        }
        if !profilePhotoName.isEmpty {
            return SleeveArt(fill: .image(profilePhotoName), seed: profilePhotoName, monogram: monogram, profileStyled: true)
        }
        return SleeveArt(fill: .placeholder, seed: "vela-room", monogram: monogram, profileStyled: false)
    }

    private var previewCaption: String {
        if !artworkName.isEmpty { return "Sleeve uses the track cover." }
        if !profilePhotoName.isEmpty { return "No cover yet, so the sleeve uses the profile photo." }
        return "No cover or profile photo, so the sleeve uses the undug placeholder."
    }

    private var sleevePreview: some View {
        TallSleeveView(
            sleeve: previewSleeve,
            title: title.isEmpty ? "Untitled track" : title,
            artistName: model.artistsByID[model.profile.artistIdentityID ?? "vela-room"]?.name ?? "Vela Room",
            genre: primary == .rap ? "Rap" : primary.title,
            releaseLabel: hasReleaseDate ? ReleaseLabel.text(for: ReleaseLabel.stamp(releaseDate)) : nil,
            explicit: explicit,
            progress: 0.35,
            isPlaying: false,
            vinylReveal: 0,
            stampOpacity: 0,
            showsChrome: true,
            scrubEnabled: false,
            onArtistTap: nil,
            onScrub: nil
        )
        .frame(height: 420)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("studioSleevePreview")
    }

    private var canSubmit: Bool {
        rights && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !contributors.isEmpty
    }

    private func submit() {
        let submission = Submission(
            id: "sub-\(UUID().uuidString.prefix(8))",
            artistID: model.profile.artistIdentityID ?? "vela-room",
            title: title,
            primaryGenre: primary,
            secondaryGenre: secondary,
            descriptors: Array(descriptors),
            explicit: explicit,
            unreleased: !hasReleaseDate || releaseDate > Date(),
            plannedReleaseDate: hasReleaseDate ? ReleaseLabel.stamp(releaseDate) : nil,
            bio: bio,
            rightsAttested: rights,
            contributors: contributors,
            sampleDisclosure: samples,
            clipFileName: clipName,
            artworkFileName: artworkName,
            profilePhotoFileName: profilePhotoName,
            excerptStartSeconds: excerptStart,
            status: .pending,
            reviewerNote: nil,
            createdAt: Date()
        )
        model.submitClip(submission)
        message = "Submitted. A reviewer must approve it before listeners hear it."
        title = ""
        rights = false
        excerptStart = 0
    }

    private func previewClip() {
        let track = Track(
            id: "studio-preview",
            artistId: model.profile.artistIdentityID ?? "vela-room",
            title: title.isEmpty ? "Preview" : title,
            primaryGenre: primary.rawValue,
            secondaryGenre: secondary?.rawValue,
            descriptors: Array(descriptors),
            explicit: explicit,
            unreleased: unreleased,
            plannedReleaseDate: hasReleaseDate ? ReleaseLabel.stamp(releaseDate) : nil,
            releaseURL: nil,
            clip: clipName,
            durationSeconds: 30,
            status: .approved,
            territories: ["US"],
            excerptStartSeconds: excerptStart
        )
        model.play(track)
    }
}
