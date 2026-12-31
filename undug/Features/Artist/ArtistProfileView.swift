import SwiftUI

struct ArtistProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var artist: Artist
    @State private var showReport = false
    @State private var confirmBlock = false

    private var tracks: [Track] {
        model.catalog.tracks.filter { $0.artistId == artist.id && $0.status == .approved && !model.blocked.contains(artist.id) }
    }

    var body: some View {
        ZStack {
            UndugBackground()
            if let path = artist.backgroundURL {
                GeometryReader { geo in
                    AsyncImage(url: URL(string: path)) { image in
                        image.resizable().scaledToFit()
                            .frame(width: geo.size.width)
                            .opacity(0.32)
                            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                    } placeholder: { Color.clear }
                }.allowsHitTesting(false)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) {
                        SleeveMedia(sleeve: model.profileArt(for: artist))
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(artist.name).font(.title2.bold())
                                if artist.verified {
                                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.sand)
                                        .accessibilityLabel("Verified artist")
                                }
                            }
                            if !artist.city.isEmpty { Label(artist.city, systemImage: "mappin").font(.subheadline) }
                            if !artist.genres.isEmpty {
                                Text(artist.genres.joined(separator: " · ")).font(.caption).foregroundStyle(Palette.sand)
                            }
                            if artist.weeklyListeners > 0 {
                                Text(artist.weeklyListeners == 1 ? "1 weekly listener" : "\(artist.weeklyListeners) weekly listeners").font(.caption)
                            }
                        }
                    }.foregroundStyle(Palette.ivory)
                    if !artist.bio.isEmpty {
                        Text(artist.bio).font(.subheadline).foregroundStyle(Palette.ivoryMuted)
                    }
                    if let raw = artist.links, let url = URL(string: raw), url.scheme == "https", let host = url.host {
                        Link(destination: url) { Label(host, systemImage: "arrow.up.right") }
                            .font(.subheadline.weight(.medium)).foregroundStyle(Palette.sand)
                    }
                    HStack(spacing: 12) {
                        Button {
                            model.toggleFollow(artist)
                        } label: {
                            HStack(spacing: 8) {
                                if model.follows.contains(artist.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Palette.warmHighlight)
                                }
                                Text(model.follows.contains(artist.id) ? "Following" : "Follow")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .foregroundStyle(model.follows.contains(artist.id) ? Palette.ivory : Palette.charcoal)
                            .background(model.follows.contains(artist.id) ? Palette.charcoalSoft : Palette.warmHighlight)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("followArtist")
                        .accessibilityLabel(model.follows.contains(artist.id) ? "Following" : "Follow")
                    }

                    Text("Clips")
                        .font(.headline)
                        .foregroundStyle(Palette.ivory)

                    ForEach(tracks) { track in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.title)
                                        .font(.headline)
                                        .foregroundStyle(Palette.ivory)
                                    HStack(spacing: 6) {
                                        Text(label(for: track))
                                            .font(.caption)
                                            .foregroundStyle(Palette.ivoryMuted)
                                        if let release = ReleaseLabel.text(for: track.plannedReleaseDate) {
                                            Text(release)
                                                .font(.caption)
                                                .foregroundStyle(Palette.ivoryMuted)
                                        }
                                    }
                                }
                                Spacer()
                                Button(model.isSaved(track) ? "Dug" : "Dig") {
                                    model.toggleSave(track)
                                }
                                .foregroundStyle(Palette.ivory)
                                Button {
                                    if model.playback.currentTrackID == track.id {
                                        model.togglePlayback()
                                    } else {
                                        model.play(track)
                                    }
                                } label: {
                                    Image(systemName: model.playback.isPlaying && model.playback.currentTrackID == track.id ? "pause.fill" : "play.fill")
                                        .foregroundStyle(Palette.charcoal)
                                        .padding(8)
                                        .background(Palette.ivory)
                                        .clipShape(Circle())
                                }
                                .accessibilityLabel(model.playback.isPlaying && model.playback.currentTrackID == track.id ? "Pause \(track.title)" : "Play \(track.title)")
                            }
                            if let link = track.releaseURL, let url = URL(string: link), !track.unreleased {
                                Button("Open reviewed release link") {
                                    model.openReleaseLink(for: track)
                                    openURL(url)
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivory)
                            } else if track.unreleased, let planned = track.plannedReleaseDate {
                                Text("Planned date \(planned). The clip stays a preview until the artist confirms release.")
                                    .font(.caption)
                                    .foregroundStyle(Palette.ivoryMuted)
                            }
                        }
                        .padding()
                        .background(Palette.charcoalSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    HStack {
                        Button("Report artist") { showReport = true }
                        Spacer()
                        Button("Block artist", role: .destructive) { confirmBlock = true }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 8)
                }
                .padding(18)
            }
        }
        .navigationTitle("Artist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(isPresented: $showReport) {
            ReportSheet(kind: .artist, targetID: artist.id, title: artist.name)
        }
        .confirmationDialog("Block \(artist.name)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                model.block(artist)
                dismiss()
            }
        } message: {
            Text("Blocked artists leave Today, Dug, and playback.")
        }
        .accessibilityIdentifier("artistProfile")
        .onAppear { model.markArtistVisited(artist) }
    }

    private func label(for track: Track) -> String {
        if track.unreleased { return "Unreleased preview" }
        if track.isReleased { return "Released" }
        return track.primaryGenre
    }
}
