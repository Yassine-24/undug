import SwiftUI

struct SavedView: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool
    @State private var selectedArtist: Artist?

    var body: some View {
        NavigationStack {
            ZStack {
                UndugBackground()
                if model.savedTracks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark")
                            .font(.largeTitle)
                            .foregroundStyle(Palette.chartreuse)
                        Text("Saved clips stay playable here.")
                            .foregroundStyle(Palette.ivory)
                        Text("Save a pick from Today and it will wait for a second listen.")
                            .font(.subheadline)
                            .foregroundStyle(Palette.ivoryMuted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(28)
                } else {
                    List {
                        ForEach(model.savedTracks) { track in
                            if let artist = model.artist(for: track) {
                                SavedRow(
                                    track: track,
                                    artist: artist,
                                    isPlaying: model.playback.isPlaying && model.playback.currentTrackID == track.id
                                ) {
                                    selectedArtist = artist
                                }
                                .listRowBackground(Palette.charcoal)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Saved")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .foregroundStyle(Palette.ivory)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(item: $selectedArtist) { artist in
                NavigationStack { ArtistProfileView(artist: artist) }
            }
        }
    }
}

struct SavedRow: View {
    @Environment(AppModel.self) private var model
    var track: Track
    var artist: Artist
    var isPlaying: Bool
    var openArtist: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image = MediaLibrary.artwork(named: artist.artwork) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Palette.charcoalSoft
                }
            }
            .frame(width: 72, height: 72)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title)
                    .font(.headline)
                    .foregroundStyle(Palette.ivory)
                Button(artist.name, action: openArtist)
                    .font(.subheadline)
                    .foregroundStyle(Palette.chartreuse)
                    .buttonStyle(.borderless)
                Text(track.unreleased ? "Unreleased preview" : (track.isReleased ? "Released" : track.primaryGenre))
                    .font(.caption)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            Spacer()
            Button {
                if model.playback.currentTrackID == track.id {
                    model.togglePlayback()
                } else {
                    model.play(track)
                }
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(Palette.charcoal)
                    .padding(10)
                    .background(Palette.chartreuse)
                    .clipShape(Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isPlaying ? "Pause \(track.title)" : "Play \(track.title)")
            .accessibilityIdentifier("savedPlay-\(track.id)")
        }
        .padding(.vertical, 6)
        .accessibilityIdentifier("saved-\(track.id)")
    }
}
