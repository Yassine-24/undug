import SwiftUI

struct CrateRecapView: View {
    @Environment(AppModel.self) private var model
    @State private var artistToOpen: Artist?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("You dug \(model.dugInFinishedCrateCount) of \(model.finishedCrateCount)")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                    .minimumScaleFactor(0.7)

                if model.diggingStreak > 0 {
                    Text("\(model.diggingStreak) days digging")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ivoryMuted)
                        .accessibilityLabel("\(model.diggingStreak) day digging streak")
                }

                let followed = model.todaysFollowedArtists()
                if !followed.isEmpty {
                    Text("Followed " + followed.map(\.name).joined(separator: " · "))
                        .foregroundStyle(Palette.ivory)
                }

                recapSection(title: "Dug", decisions: model.recapDecisions(dug: true), dugSection: true)
                recapSection(title: "Skipped", decisions: model.recapDecisions(dug: false), dugSection: false)

                if model.dailySet?.extraTrackIDs.isEmpty != false {
                    Button {
                        model.requestMorePicks()
                    } label: {
                        Text("Dig deeper")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .foregroundStyle(Palette.charcoal)
                            .background(Palette.ivory)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("morePicks")
                }

                Text("New crate drops tomorrow")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 120)
        }
        .accessibilityIdentifier("crateRecap")
        .sheet(item: $artistToOpen) { artist in
            NavigationStack { ArtistProfileView(artist: artist) }
        }
    }

    private func recapSection(title: String, decisions: [CrateDecision], dugSection: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(Palette.ivory)
            if decisions.isEmpty {
                Text(dugSection ? "Nothing dug in this crate." : "No skips in this crate.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                ForEach(decisions) { decision in
                    if let track = model.playableTrack(id: decision.trackID) ?? model.tracksByID[decision.trackID],
                       let artist = model.artist(for: track) {
                        recapRow(track: track, artist: artist, decision: decision, dugSection: dugSection)
                    }
                }
            }
        }
    }

    private func recapRow(track: Track, artist: Artist, decision: CrateDecision, dugSection: Bool) -> some View {
        let playing = model.playback.currentTrackID == track.id && model.playback.isPlaying
        return HStack(spacing: 12) {
            SleeveMedia(sleeve: model.sleeveArt(for: track))
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(1)
                Button(artist.name) { artistToOpen = artist }
                    .font(.caption)
                    .foregroundStyle(Palette.ivoryMuted)
                if decision.barelyHeard {
                    Text("barely heard")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Palette.charcoal)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Palette.chartreuse)
                        .clipShape(Capsule())
                        .accessibilityLabel("Barely heard")
                }
            }
            Spacer(minLength: 8)
            Button {
                if model.playback.currentTrackID == track.id {
                    model.togglePlayback()
                } else {
                    model.play(track)
                }
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.charcoal)
                    .frame(width: 36, height: 36)
                    .background(Palette.ivory)
                    .clipShape(Circle())
            }
            .accessibilityLabel(playing ? "Pause \(track.title)" : "Replay \(track.title)")
            if !dugSection {
                Button("Dig") {
                    model.digFromRecap(track)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.charcoal)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Palette.chartreuse)
                .clipShape(Capsule())
                .accessibilityLabel("Dig \(track.title)")
            }
        }
        .padding(8)
        .background(Palette.charcoalSoft.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
