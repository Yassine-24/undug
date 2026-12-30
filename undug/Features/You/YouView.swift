import SwiftUI

struct YouView: View {
    @Environment(AppModel.self) private var model
    @State private var genres: Set<Genre> = []
    @State private var artistToOpen: Artist?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    tasteSection
                    statsSection
                    followingSection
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
            .sheet(isPresented: $showSettings) {
                SettingsView()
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
                                    .fill(bar.genre == week.leading ? Palette.warmHighlight : Palette.sage.opacity(0.55))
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
