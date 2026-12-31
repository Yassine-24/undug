import SwiftUI

struct YouView: View {
    @Environment(AppModel.self) private var model
    @State private var artistToOpen: Artist?
    @State private var showSettings = ProcessInfo.processInfo.arguments.contains("-undugShowSettings")
    @State private var showEditProfile = false
    @State private var showAllFavorites = false
    @State private var showAllDug = false
    @State private var showAllFollowing = false
    @State private var showReviewQueue = false

    private var favoriteArtists: [Artist] {
        model.profile.favoriteArtistIDs
            .compactMap { model.artistsByID[$0] }
            .filter { !model.blocked.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    statsRow
                    if model.isReviewerAccount { reviewerCard }
                    favoriteArtistsCard
                    tasteCard
                    if !model.mostDugArtists.isEmpty { mostDugCard }
                    followingCard
                }
                .padding(20)
                .padding(.bottom, 24)
            }
            .background { UndugBackground() }
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Palette.ivory)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("openSettings")
                }
            }
            .sheet(item: $artistToOpen) { artist in
                NavigationStack { ArtistProfileView(artist: artist) }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showEditProfile) { EditProfileView() }
            .sheet(isPresented: $showReviewQueue) {
                NavigationStack { ReviewQueueView() }
            }
            .sheet(isPresented: $showAllFavorites) {
                TasteListView(title: "Favorite artists", artists: favoriteArtists, onOpen: { artistToOpen = $0 })
            }
            .sheet(isPresented: $showAllDug) {
                TasteListView(title: "Most dug", artists: model.mostDugArtists.map(\.artist), onOpen: { artistToOpen = $0 })
            }
            .sheet(isPresented: $showAllFollowing) {
                TasteListView(title: "Following", artists: model.followedArtists, onOpen: { artistToOpen = $0 })
            }
        }
        .accessibilityIdentifier("youPage")
    }

    private var header: some View {
        HStack(spacing: 14) {
            profilePhoto
            VStack(alignment: .leading, spacing: 4) {
                Text(displayName)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                Text("@\(model.profile.username ?? model.currentUser?.username ?? "listener")")
                    .foregroundStyle(Palette.ivoryMuted)
                Button("Edit profile") { showEditProfile = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.warmHighlight)
                    .accessibilityIdentifier("editProfileButton")
            }
            Spacer()
        }
    }

    private var profilePhoto: some View {
        Group {
            if let image = MediaLibrary.artwork(named: model.profile.photoFileName) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Palette.sand)
                    .padding(10)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())
    }

    private var displayName: String {
        let name = model.profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        return model.profile.username ?? "You"
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            statCard("Streak", value: "\(model.diggingStreak)")
            statDivider
            statCard("Dug", value: "\(model.saved.count)")
            statDivider
            statCard("Crates", value: "\(model.crateHistory.count)")
        }
        .padding(.vertical, 8)
        .background(Palette.charcoalSoft.opacity(0.52), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Palette.sage.opacity(0.2))
            .frame(width: 1, height: 32)
    }

    private func statCard(_ title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(Palette.ivory)
            Text(title)
                .font(.caption)
                .foregroundStyle(Palette.ivoryMuted)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
    }

    private var favoriteArtistsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader("Favorite artists") { showAllFavorites = true }
            if favoriteArtists.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Pick artists you want to keep close.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.ivoryMuted)
                    Button {
                        model.selectedTab = .today
                    } label: {
                        Label("Explore today’s crate", systemImage: "square.stack")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.warmHighlight)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(favoriteArtists) { artist in
                            Button {
                                artistToOpen = artist
                            } label: {
                                favoriteArtistTile(artist)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(artist.name), favorite artist")
                            .accessibilityIdentifier("favorite-\(artist.id)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .contentMargins(.trailing, 4, for: .scrollContent)
            }
        }
        .padding(.top, 2)
    }

    private func favoriteArtistTile(_ artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if let image = MediaLibrary.artwork(named: artist.artwork) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [Palette.moss, Palette.charcoalSoft],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Text(AppModel.monogram(artist.name))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Palette.ivory)
                    }
                }
            }
            .frame(width: 104, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(artist.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.ivory)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 104, alignment: .leading)
            Text(artist.genres.first ?? "Artist")
                .font(.caption)
                .foregroundStyle(Palette.ivoryMuted)
                .lineLimit(1)
                .frame(width: 104, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private var tasteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your sound")
                    .font(.headline)
                    .foregroundStyle(Palette.ivory)
                Spacer()
                Button("Edit") { showEditProfile = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.warmHighlight)
                    .frame(minHeight: 44)
            }
            if model.profile.favoriteGenres.isEmpty {
                Text("Choose a few genres and your crate will learn where to dig.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                    ForEach(model.profile.favoriteGenres) { genre in
                        Text(genre.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.ivory)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Palette.moss.opacity(0.42), in: Capsule())
                    }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .contentMargins(.horizontal, 0)
                .accessibilityLabel("Your sound genres")
            }
        }
        .padding(.top, 2)
    }

    private var reviewerCard: some View {
        Button { showReviewQueue = true } label: {
            HStack(spacing: 13) {
                Image(systemName: "checkmark.bubble.fill")
                    .font(.title3)
                    .foregroundStyle(Palette.chartreuse)
                    .frame(width: 42, height: 42)
                    .background(Palette.moss.opacity(0.28), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Reviewer queue")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                    Text("Review new songs and listener reports")
                        .font(.caption)
                        .foregroundStyle(Palette.ivoryMuted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.sand)
            }
            .padding(14)
            .background(Palette.charcoalSoft.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("openReviewerQueue")
    }

    private var mostDugCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeader("Most dug") { showAllDug = true }
            ForEach(model.mostDugArtists.prefix(3), id: \.artist.id) { row in
                Button {
                    artistToOpen = row.artist
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "opticaldisc")
                            .foregroundStyle(Palette.sand)
                            .frame(width: 22)
                        Text(row.artist.name)
                            .foregroundStyle(Palette.ivory)
                        Spacer()
                        Text("\(row.count) digs")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
    }

    private var followingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeader("Following") { showAllFollowing = true }
            if model.followedArtists.isEmpty {
                Text("Follow an artist from their profile to find them here.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                ForEach(model.followedArtists.prefix(3)) { artist in
                    Button {
                        artistToOpen = artist
                    } label: {
                        HStack {
                            Text(artist.name).foregroundStyle(Palette.ivory)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.ivoryMuted)
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("following-\(artist.id)")
                }
            }
        }
        .padding(.top, 2)
    }

    private func cardHeader(_ title: String, seeAll: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.ivory)
            Spacer()
            Button("See all", action: seeAll)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.warmHighlight)
                .frame(minHeight: 44)
        }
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

private struct TasteListView: View {
    var title: String = "Artists"
    var artists: [Artist]
    var onOpen: (Artist) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(artists) { artist in
                Button(artist.name) {
                    dismiss()
                    onOpen(artist)
                }
            }
            .scrollContentBackground(.hidden)
            .background { UndugBackground() }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
