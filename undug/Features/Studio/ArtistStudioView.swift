import SwiftUI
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
    @State private var planned = ""
    @State private var contributors = ""
    @State private var samples = "None"
    @State private var rights = false
    @State private var clipName = "vela-room-small-room.m4a"
    @State private var artworkName = "vela-room.jpg"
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
            }

            Section("Excerpt") {
                Text("Pilot clips are about 30 seconds. Sample data uses generated placeholder audio, never streaming-service files.")
                    .font(.footnote)
                Picker("Placeholder clip", selection: $clipName) {
                    Text("Small Room").tag("vela-room-small-room.m4a")
                    Text("First Crowd").tag("vela-room-first-crowd.m4a")
                    Text("Porch Light Cipher").tag("mira-vale-porch-light-cipher.m4a")
                }
                Picker("Placeholder artwork", selection: $artworkName) {
                    Text("Vela Room sleeve").tag("vela-room.jpg")
                    Text("Mira Vale sleeve").tag("mira-vale.jpg")
                    Text("Night Orchard sleeve").tag("night-orchard.jpg")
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
                Toggle("Unreleased", isOn: $unreleased)
                if unreleased {
                    TextField("Planned date (optional)", text: $planned)
                }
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
        }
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
            unreleased: unreleased,
            plannedReleaseDate: planned.isEmpty ? nil : planned,
            bio: bio,
            rightsAttested: rights,
            contributors: contributors,
            sampleDisclosure: samples,
            clipFileName: clipName,
            artworkFileName: artworkName,
            status: .pending,
            reviewerNote: nil,
            createdAt: Date()
        )
        model.submitClip(submission)
        message = "Submitted. A reviewer must approve it before listeners hear it."
        title = ""
        rights = false
    }
}
