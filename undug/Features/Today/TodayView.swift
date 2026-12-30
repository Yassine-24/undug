import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool
    @State private var dragOffset: CGFloat = 0
    @State private var showArtist = false
    @State private var showReport = false

    var body: some View {
        NavigationStack {
            ZStack {
                UndugBackground()
                if model.showRecap {
                    RecapView()
                } else if let track = model.currentTrack, let artist = model.artist(for: track) {
                    card(track: track, artist: artist)
                } else {
                    emptyState
                }
            }
            .navigationBarTitleDisplayMode(.inline)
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
            .sheet(isPresented: $showArtist) {
                if let track = model.currentTrack, let artist = model.artist(for: track) {
                    NavigationStack { ArtistProfileView(artist: artist) }
                }
            }
            .sheet(isPresented: $showReport) {
                if let track = model.currentTrack {
                    ReportSheet(kind: .track, targetID: track.id, title: track.title)
                }
            }
            .task {
                while !Task.isCancelled {
                    model.tickListenProgress()
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }

    private func card(track: Track, artist: Artist) -> some View {
        let index = (model.dailySet?.currentIndex ?? 0) + 1
        let total = model.dailySet?.activeIDs.count ?? 0
        let isPlaying = model.playback.currentTrackID == track.id && model.playback.isPlaying
        let progress = model.playback.currentTrackID == track.id ? model.playback.progress : 0
        return VStack(spacing: 14) {
            HStack {
                WordmarkView(light: true, height: 28)
                Spacer()
            }
            HStack {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
                Spacer()
                Text(String(format: "%02d  /  %02d", index, total))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Palette.chartreuse)
                    .accessibilityLabel("Track \(index) of \(total)")
            }

            SleeveImage(artworkName: artist.artwork, cornerRadius: 22)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                .offset(y: dragOffset)
                .gesture(swipe)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(track.title) by \(artist.name)")
                .accessibilityHint("Swipe up for the next pick, or use the Next button.")
                .accessibilityAction(named: "Next pick") { model.move(by: 1) }
                .accessibilityAction(named: "Previous pick") { model.move(by: -1) }
                .accessibilityAction(named: model.isSaved(track) ? "Remove save" : "Save") { model.toggleSave(track) }
                .accessibilityAction(named: "Play or pause") { model.togglePlayback() }
                .accessibilityIdentifier("todaySleeve")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(track.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Palette.ivory)
                    if track.explicit {
                        Text("E")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Palette.ivory.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(Palette.ivory)
                            .accessibilityLabel("Explicit")
                    }
                }
                Button {
                    showArtist = true
                } label: {
                    Text(artist.name)
                        .font(.headline)
                        .foregroundStyle(Palette.chartreuse)
                }
                .accessibilityIdentifier("openArtist")
                HStack(spacing: 8) {
                    Text(track.primaryGenre)
                    if track.unreleased {
                        Text("Unreleased preview")
                    } else if track.isReleased {
                        Text("Released")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ProgressView(value: progress)
                .tint(Palette.chartreuse)
                .accessibilityLabel("Clip progress")
                .accessibilityValue("\(Int(progress * 100)) percent")

            HStack(spacing: 12) {
                controlButton(system: isPlaying ? "pause.fill" : "play.fill", label: isPlaying ? "Pause" : "Play") {
                    model.togglePlayback()
                }
                controlButton(system: model.isSaved(track) ? "bookmark.fill" : "bookmark", label: model.isSaved(track) ? "Saved" : "Save", emphasized: model.isSaved(track)) {
                    model.toggleSave(track)
                }
                .accessibilityIdentifier("saveButton")
                controlButton(system: model.follows.contains(artist.id) ? "heart.fill" : "heart", label: model.follows.contains(artist.id) ? "Following" : "Follow") {
                    model.toggleFollow(artist)
                }
            }

            HStack {
                Button("Previous") { model.move(by: -1) }
                    .disabled((model.dailySet?.currentIndex ?? 0) == 0)
                Spacer()
                Button("Report") { showReport = true }
                    .foregroundStyle(Palette.ivoryMuted)
                Spacer()
                Button("Next") { model.move(by: 1) }
                    .accessibilityIdentifier("nextPick")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.ivory)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if model.playback.currentTrackID != track.id {
                    model.play(track)
                }
            }
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                dragOffset = value.translation.height / 8
            }
            .onEnded { value in
                dragOffset = 0
                if value.translation.height < -70 {
                    model.move(by: 1)
                } else if value.translation.height > 70 {
                    model.move(by: -1)
                }
            }
    }

    private func controlButton(system: String, label: String, emphasized: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: system)
                    .font(.title3)
                Text(label)
                    .font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .foregroundStyle(emphasized ? Palette.charcoal : Palette.ivory)
            .background(emphasized ? Palette.chartreuse : Palette.charcoalSoft)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            WordmarkView(light: true, height: 36)
            Text("No cleared picks are ready for this crate.")
                .foregroundStyle(Palette.ivory)
                .multilineTextAlignment(.center)
            if let note = model.remainingSupplyNote {
                Text(note)
                    .foregroundStyle(Palette.ivoryMuted)
                    .multilineTextAlignment(.center)
            }
            PrimaryButton(title: "Open Saved") {
                model.selectedTab = .saved
            }
        }
        .padding(28)
    }
}

struct RecapView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Today’s recap")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                Text("Saves and follows from this crate. You can replay anything you kept.")
                    .foregroundStyle(Palette.ivoryMuted)

                recapSection(title: "Saved", empty: "No saves yet. The day’s picks are still here if you want another listen.") {
                    ForEach(model.todaysSavedTracks()) { track in
                        recapRow(track)
                    }
                }

                recapSection(title: "Followed", empty: "No new follows today.") {
                    ForEach(model.todaysFollowedArtists()) { artist in
                        Text(artist.name)
                            .foregroundStyle(Palette.ivory)
                    }
                }

                if model.dailySet?.extraTrackIDs.isEmpty != false {
                    PrimaryButton(title: "Hear five more") {
                        model.requestMorePicks()
                    }
                    .accessibilityIdentifier("morePicks")
                }

                PrimaryButton(title: "Replay today’s picks", filled: false) {
                    if var set = model.dailySet {
                        set.showingExtras = false
                        set.currentIndex = 0
                        model.dailySet = set
                        model.showRecap = false
                        if let track = model.currentTrack {
                            model.play(track)
                        }
                    }
                }

                if let note = model.remainingSupplyNote {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Palette.ivoryMuted)
                }
            }
            .padding(24)
        }
    }

    private func recapSection<Content: View>(title: String, empty: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.chartreuse)
            if (title == "Saved" && model.todaysSavedTracks().isEmpty) ||
                (title == "Followed" && model.todaysFollowedArtists().isEmpty) {
                Text(empty)
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                content()
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.charcoalSoft)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func recapRow(_ track: Track) -> some View {
        HStack {
            Text(track.title)
                .foregroundStyle(Palette.ivory)
            Spacer()
            Button("Play") {
                model.play(track)
            }
            .foregroundStyle(Palette.chartreuse)
        }
    }
}
