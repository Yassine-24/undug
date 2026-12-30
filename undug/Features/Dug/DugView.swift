import SwiftUI

private enum DugSort: String, CaseIterable, Identifiable {
    case recent
    case artist
    case genre

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: return "Recent"
        case .artist: return "Artist"
        case .genre: return "Genre"
        }
    }
}

struct DugView: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool
    @State private var filter: Genre?
    @State private var sort: DugSort = .recent
    @State private var query = ""
    @State private var showFilters = false
    @State private var selectedArtist: Artist?
    @State private var openFilterOnAppear = ProcessInfo.processInfo.arguments.contains("-undugShowFilters")

    private var searching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var visibleTracks: [Track] {
        let filtered = model.dugTracks.filter { track in
            if let filter, !track.genres.contains(filter) { return false }
            let artistName = model.artist(for: track)?.name ?? ""
            return CrateRecapLogic.matches(query, title: track.title, artistName: artistName)
        }
        switch sort {
        case .recent:
            return filtered
        case .artist:
            return filtered.sorted { lhs, rhs in
                let left = model.artist(for: lhs)?.name ?? ""
                let right = model.artist(for: rhs)?.name ?? ""
                if left != right { return left < right }
                return lhs.title < rhs.title
            }
        case .genre:
            return filtered.sorted { lhs, rhs in
                if lhs.primaryGenre != rhs.primaryGenre { return lhs.primaryGenre < rhs.primaryGenre }
                return lhs.title < rhs.title
            }
        }
    }

    private var matchingArtists: [Artist] {
        model.artistsMatching(query)
    }

    private var filterSummary: String? {
        var parts: [String] = []
        if sort != .recent { parts.append(sort.title) }
        if let filter { parts.append(chipTitle(filter)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dug")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Palette.ivory)
                    Text("\(model.dugThisMonthCount) dug this month")
                        .font(.subheadline)
                        .foregroundStyle(Palette.ivoryMuted)
                }
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.title3)
                        .foregroundStyle(Palette.ivory)
                }
                .accessibilityLabel("You")
            }

            searchBar

            HStack(spacing: 8) {
                Button {
                    showFilters = true
                } label: {
                    Label("Sort & filter", systemImage: "line.3.horizontal.decrease")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dugSort")
                .accessibilityLabel("Sort and filter")

                if let filterSummary {
                    Button {
                        sort = .recent
                        filter = nil
                    } label: {
                        HStack(spacing: 6) {
                            Text(filterSummary)
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.charcoal)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Palette.chartreuse)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear \(filterSummary)")
                    .accessibilityIdentifier("dugFilterChip")
                }

                Spacer()
                Button {
                    if model.playAllActive {
                        model.playback.pause()
                        model.playAllActive = false
                        model.syncPlaybackState()
                    } else {
                        model.playAllDug(visibleTracks)
                    }
                } label: {
                    Text(model.playAllActive && model.playback.isPlaying ? "Pause all" : "Play all dug")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.charcoal)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Palette.chartreuse)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(visibleTracks.isEmpty)
                .accessibilityIdentifier("playAllDug")
            }

            if searching {
                artistResults
            } else {
                artistsRow
            }

            if model.dugTracks.isEmpty && !searching {
                emptyLibrary
            } else if visibleTracks.isEmpty && matchingArtists.isEmpty {
                noResults
            } else if !visibleTracks.isEmpty {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(visibleTracks) { track in
                            if let artist = model.artist(for: track) {
                                dugTile(track: track, artist: artist)
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
            } else {
                Spacer()
            }

            if let trackID = model.playback.currentTrackID, let track = model.playableTrack(id: trackID), let artist = model.artist(for: track) {
                miniPlayer(track: track, artist: artist)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.charcoal.ignoresSafeArea())
        .sheet(item: $selectedArtist) { artist in
            NavigationStack { ArtistProfileView(artist: artist) }
        }
        .sheet(isPresented: $showFilters) {
            filterSheet
        }
        .onAppear {
            if openFilterOnAppear {
                showFilters = true
                openFilterOnAppear = false
            }
            if ProcessInfo.processInfo.arguments.contains("-undugSearchEmpty") {
                query = "zzzz-no-match"
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.ivoryMuted)
            TextField("Search songs or artists", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(Palette.ivory)
                .accessibilityIdentifier("dugSearch")
            if searching {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.ivoryMuted)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var artistsRow: some View {
        let artists = model.libraryArtists
        if !artists.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(artists) { artist in
                        artistAvatar(artist)
                    }
                }
                .padding(.vertical, 2)
            }
            .accessibilityIdentifier("dugArtists")
        }
    }

    @ViewBuilder
    private var artistResults: some View {
        if !matchingArtists.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Artists")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ivoryMuted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(matchingArtists) { artist in
                            artistAvatar(artist)
                        }
                    }
                }
            }
            .accessibilityIdentifier("dugArtistResults")
        }
    }

    private func artistAvatar(_ artist: Artist) -> some View {
        Button {
            selectedArtist = artist
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    SleeveMedia(sleeve: model.profileArt(for: artist))
                        .frame(width: 58, height: 58)
                        .clipShape(Circle())
                    if model.artistHasNewTrack(artist) {
                        Circle()
                            .fill(Palette.chartreuse)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Palette.charcoal, lineWidth: 2))
                            .offset(x: 2, y: -2)
                            .accessibilityLabel("New track")
                    }
                }
                Text(artist.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(1)
                    .frame(width: 68)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.artistHasNewTrack(artist) ? "\(artist.name), new track" : artist.name)
        .accessibilityIdentifier("dugArtist-\(artist.id)")
    }

    private var emptyLibrary: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("Your Dug crate is empty")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ivory)
            Text("Dig a record from today’s crate and it lands here.")
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .multilineTextAlignment(.center)
            Button("Open today’s crate") {
                model.selectedTab = .today
            }
            .font(.headline)
            .foregroundStyle(Palette.charcoal)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Palette.chartreuse)
            .clipShape(Capsule())
            .accessibilityIdentifier("openTodaysCrate")
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var noResults: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("No results")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ivory)
            Text("Nothing in Dug matches that. Today’s crate is still open.")
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .multilineTextAlignment(.center)
            Button("Open today’s crate") {
                model.selectedTab = .today
            }
            .font(.headline)
            .foregroundStyle(Palette.charcoal)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Palette.chartreuse)
            .clipShape(Capsule())
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("dugNoResults")
    }

    private var filterSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Sort")
                    .font(.headline)
                    .foregroundStyle(Palette.ivory)
                HStack(spacing: 8) {
                    ForEach(DugSort.allCases) { option in
                        filterChip(title: option.title, selected: sort == option) { sort = option }
                    }
                }
                Text("Genre")
                    .font(.headline)
                    .foregroundStyle(Palette.ivory)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(title: "All", selected: filter == nil) { filter = nil }
                        ForEach(Genre.allCases) { genre in
                            filterChip(title: chipTitle(genre), selected: filter == genre) { filter = genre }
                        }
                    }
                }
                Spacer()
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.charcoal)
            .navigationTitle("Sort & filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showFilters = false }
                }
            }
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("dugFilterSheet")
    }

    private func dugTile(track: Track, artist: Artist) -> some View {
        let playing = model.playback.currentTrackID == track.id
        return Button {
            if playing {
                model.togglePlayback()
            } else {
                model.play(track)
            }
        } label: {
            Color.clear
                .aspectRatio(1.2, contentMode: .fit)
                .overlay {
                    ZStack(alignment: .bottomLeading) {
                        SleeveMedia(sleeve: model.sleeveArt(for: track))
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                            .clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                                .lineLimit(1)
                            Text(playing && model.playback.isPlaying ? "now playing" : artist.name)
                                .font(.caption)
                                .foregroundStyle(Palette.ivory.opacity(0.86))
                            if let release = ReleaseLabel.text(for: track.plannedReleaseDate) {
                                Text(release)
                                    .font(.caption2)
                                    .foregroundStyle(Palette.ivory.opacity(0.78))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(playing ? Palette.chartreuse : Color.white.opacity(0.06), lineWidth: playing ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Open artist") { selectedArtist = artist }
            Button(model.playback.isPlaying && playing ? "Pause" : "Play") {
                if playing { model.togglePlayback() } else { model.play(track) }
            }
            Button(model.isSaved(track) ? "Remove from Dug" : "Dig") {
                model.toggleSave(track)
            }
        }
        .accessibilityAction(named: "Open artist") { selectedArtist = artist }
        .accessibilityLabel("\(track.title) by \(artist.name)")
        .accessibilityIdentifier("dug-\(track.id)")
    }

    private func miniPlayer(track: Track, artist: Artist) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                SleeveMedia(sleeve: model.sleeveArt(for: track))
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivory)
                        .lineLimit(1)
                    Button(artist.name) { selectedArtist = artist }
                        .font(.caption)
                        .foregroundStyle(Palette.ivoryMuted)
                    if let release = ReleaseLabel.text(for: track.plannedReleaseDate) {
                        Text(release)
                            .font(.caption2)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                }
                Spacer()
                Button {
                    model.togglePlayback()
                } label: {
                    Image(systemName: model.playback.isPlaying ? "pause.fill" : "play.fill")
                        .foregroundStyle(Palette.ivory)
                }
                .accessibilityLabel(model.playback.isPlaying ? "Pause" : "Play")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule()
                        .fill(Palette.chartreuse)
                        .frame(width: max(4, geo.size.width * model.playback.progress))
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .undugGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier("dugMiniPlayer")
    }

    private func filterChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Palette.charcoal : Palette.ivory)
                .background(selected ? Palette.chartreuse : Color.white.opacity(0.08))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func chipTitle(_ genre: Genre) -> String {
        switch genre {
        case .rap: return "Rap"
        case .alternativeHipHop: return "Alt hip-hop"
        default: return genre.title
        }
    }
}
