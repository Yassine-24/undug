import SwiftUI

struct YouView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var genres: Set<Genre> = []
    @State private var artistCode = ""
    @State private var reviewerCode = ""
    @State private var inviteMessage: String?
    @State private var artistToOpen: Artist?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    tasteSection
                    statsSection
                    followingSection
                    settingsSection
                }
                .padding(22)
                .padding(.bottom, 24)
            }
            .background(Palette.charcoal.ignoresSafeArea())
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $artistToOpen) { artist in
                NavigationStack { ArtistProfileView(artist: artist) }
            }
        }
        .onAppear { genres = Set(model.profile.favoriteGenres) }
        .accessibilityIdentifier("youPage")
    }

    private var tasteSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Taste")
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ivory)
            Text("Genres")
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            FlowChips(genres: Genre.allCases, selected: genres) { genre in
                if genres.contains(genre) { genres.remove(genre) } else { genres.insert(genre) }
                model.setFavoriteGenres(Array(genres))
                Haptics.select()
            }
            Text("Most dug")
                .font(.headline)
                .foregroundStyle(Palette.ivory)
                .padding(.top, 4)
            if model.mostDugArtists.isEmpty {
                Text("Artists you dig will collect here.")
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                ForEach(model.mostDugArtists, id: \.artist.id) { row in
                    Button {
                        artistToOpen = row.artist
                    } label: {
                        HStack {
                            Text(row.artist.name)
                                .foregroundStyle(Palette.ivory)
                            Spacer()
                            Text("\(row.count)")
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Taste shift")
                .font(.headline)
                .foregroundStyle(Palette.ivory)
                .padding(.top, 4)
            Text("What you dug over the last four weeks.")
                .font(.footnote)
                .foregroundStyle(Palette.ivoryMuted)
            ForEach(model.tasteShift) { week in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(week.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.ivory)
                        Spacer()
                        Text(week.summary)
                            .font(.caption)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                    GeometryReader { geo in
                        HStack(spacing: 3) {
                            ForEach(week.bars, id: \.genre) { bar in
                                Capsule()
                                    .fill(bar.genre == week.leading ? Palette.chartreuse : Palette.ivory.opacity(0.35))
                                    .frame(width: max(6, geo.size.width * bar.share))
                            }
                        }
                    }
                    .frame(height: 8)
                }
            }
        }
    }

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Digging")
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ivory)
            statRow("Streak", value: model.diggingStreak == 1 ? "1 day" : "\(model.diggingStreak) days")
            statRow("Total dug", value: "\(model.saved.count)")
            statRow("Found early", value: "\(model.earlyFindArtists.count)")
            Text("Found early means you dug the artist while they were under 50 weekly listeners.")
                .font(.footnote)
                .foregroundStyle(Palette.ivoryMuted)
            if !model.earlyFindArtists.isEmpty {
                ForEach(model.earlyFindArtists) { artist in
                    Button(artist.name) { artistToOpen = artist }
                        .foregroundStyle(Palette.ivory)
                }
            }
        }
    }

    private var followingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Following")
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ivory)
            if model.followedArtists.isEmpty {
                Text("Artists you follow show up here. This list stays private.")
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                ForEach(model.followedArtists) { artist in
                    Button {
                        artistToOpen = artist
                    } label: {
                        HStack {
                            Text(artist.name)
                                .foregroundStyle(Palette.ivory)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Palette.ivoryMuted)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("following-\(artist.id)")
                }
            }
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings")
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ivory)

            settingsCard(title: "Account") {
                if let age = model.profile.ageBand {
                    Text("Age band: \(age.title)")
                }
                Text("This pilot keeps your listening on this device.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivoryMuted)
            }

            settingsCard(title: "Notifications") {
                Toggle("Crate reminders", isOn: Binding(
                    get: { model.notificationsEnabled },
                    set: { model.setNotificationsEnabled($0) }
                ))
                .tint(Palette.chartreuse)
                Text("A local reminder when a new crate is ready. Nothing is sent from a server in this pilot.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivoryMuted)
            }

            settingsCard(title: "Privacy") {
                Toggle("Learn from listening", isOn: Binding(
                    get: { model.profile.behavioralPersonalizationEnabled },
                    set: { model.setPersonalization($0) }
                ))
                .tint(Palette.chartreuse)
                Text(model.profile.ageBand == .teen
                     ? "Teen personalization stays off unless you turn it on. Digs and follows stay private."
                     : "When this is off, picks use genres and follows only.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivoryMuted)
                Text("There is no public profile, follower list, or comments.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivoryMuted)
            }

            settingsCard(title: "Artist invite") {
                if model.profile.ageBand?.canUpload != true {
                    Text("Artist tools require an invitation and an 18+ check.")
                } else if model.profile.artistInviteUnlocked {
                    NavigationLink("Open artist studio") { ArtistStudioView() }
                } else {
                    TextField("Invite code", text: $artistCode)
                        .textInputAutocapitalization(.characters)
                    Button("Unlock studio") {
                        inviteMessage = model.unlockArtist(code: artistCode)
                            ? "Studio unlocked."
                            : "That invite is not valid for this account."
                    }
                }
            }

            settingsCard(title: "Reviewer") {
                if model.profile.reviewerUnlocked {
                    NavigationLink("Open review queue") { ReviewQueueView() }
                } else {
                    TextField("Reviewer code", text: $reviewerCode)
                        .textInputAutocapitalization(.characters)
                    Button("Unlock review queue") {
                        inviteMessage = model.unlockReviewer(code: reviewerCode)
                            ? "Review queue unlocked."
                            : "That reviewer code is not valid."
                    }
                }
            }

            settingsCard(title: "Safety") {
                NavigationLink("Support and rights form") { SupportView() }
                Text("Blocked artists: \(model.blocked.count)")
            }

            settingsCard(title: "Pilot") {
                Text("This build uses a local sample catalog. No backend keys are required.")
                Text("Demo artist code: UNDUG-ARTIST")
                    .font(.footnote)
                Text("Demo reviewer code: UNDUG-REVIEW")
                    .font(.footnote)
                Button("Reset local pilot data", role: .destructive) {
                    model.resetPilot()
                    dismiss()
                }
            }

            if let inviteMessage {
                Text(inviteMessage)
                    .foregroundStyle(Palette.ivoryMuted)
            }
        }
        .foregroundStyle(Palette.ivory)
    }

    private func statRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(Palette.ivoryMuted)
            Spacer()
            Text(value)
                .font(.headline)
                .foregroundStyle(Palette.ivory)
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.charcoalSoft)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct TasteWeek: Identifiable, Equatable {
    var id: String
    var label: String
    var summary: String
    var leading: Genre?
    var bars: [TasteBar]
}

struct TasteBar: Equatable {
    var genre: Genre
    var share: CGFloat
}

struct DugArtistCount {
    var artist: Artist
    var count: Int
}
