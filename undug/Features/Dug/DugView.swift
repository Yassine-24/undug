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
    @State private var selectedArtist: Artist?

    private var visibleTracks: [Track] {
        let filtered = model.dugTracks.filter { track in
            guard let filter else { return true }
            return track.genres.contains(filter)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                .accessibilityLabel("Settings")
            }

            HStack(spacing: 8) {
                ForEach(DugSort.allCases) { option in
                    filterChip(title: option.title, selected: sort == option) { sort = option }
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "All", selected: filter == nil) { filter = nil }
                    ForEach(Genre.allCases) { genre in
                        filterChip(title: chipTitle(genre), selected: filter == genre) { filter = genre }
                    }
                }
            }
            .accessibilityIdentifier("dugSort")

            if visibleTracks.isEmpty {
                Spacer()
                Text(model.dugTracks.isEmpty ? "Dig a record from today’s crate and it lands here." : "No dug records in this genre.")
                    .foregroundStyle(Palette.ivoryMuted)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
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
