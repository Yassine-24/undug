import SwiftUI

struct YouView: View {
    @Environment(AppModel.self) private var model
    @State private var artistToOpen: Artist?
    @State private var showSettings = false
    @State private var showEditProfile = false
    @State private var showAllTaste = false
    @State private var showAllFollowing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    statsRow
                    tasteCard
                    followingCard
                    Button("Settings") { showSettings = true }
                        .font(.headline)
                        .foregroundStyle(Palette.warmHighlight)
                        .accessibilityIdentifier("openSettings")
                }
                .padding(22)
                .padding(.bottom, 24)
            }
            .background { UndugBackground() }
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $artistToOpen) { artist in
                NavigationStack { ArtistProfileView(artist: artist) }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showEditProfile) { EditProfileView() }
            .sheet(isPresented: $showAllTaste) { TasteListView(artists: model.mostDugArtists.map(\.artist), onOpen: { artistToOpen = $0 }) }
            .sheet(isPresented: $showAllFollowing) { TasteListView(artists: model.followedArtists, onOpen: { artistToOpen = $0 }) }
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
        HStack(spacing: 10) {
            statCard("Streak", value: "\(model.diggingStreak)")
            statCard("Dug", value: "\(model.saved.count)")
            statCard("Crates", value: "\(model.crateHistory.count)")
        }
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
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .undugGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), glow: 0.35)
    }

    private var tasteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeader("Taste") { showAllTaste = true }
            if model.profile.favoriteGenres.isEmpty {
                Text("Add genres in Edit profile.")
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                Text(model.profile.favoriteGenres.map(\.title).joined(separator: " · "))
                    .foregroundStyle(Palette.ivory)
            }
            if model.mostDugArtists.isEmpty {
                Text("Artists you dig will collect here.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                ForEach(model.mostDugArtists.prefix(3), id: \.artist.id) { row in
                    Button {
                        artistToOpen = row.artist
                    } label: {
                        HStack {
                            Text(row.artist.name).foregroundStyle(Palette.ivory)
                            Spacer()
                            Text("\(row.count)").foregroundStyle(Palette.ivoryMuted)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
    }

    private var followingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            cardHeader("Following") { showAllFollowing = true }
            if model.followedArtists.isEmpty {
                Text("Artists you follow show up here.")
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
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("following-\(artist.id)")
                }
            }
        }
        .padding(16)
        .undugGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), glow: 0.3)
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
            .navigationTitle("See all")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
