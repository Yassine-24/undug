import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showSettings: Bool

    @State private var drag: CGSize = .zero
    @State private var flying: FlyAway?
    @State private var showArtist = false
    @State private var showReport = false
    @State private var confirmBlock = false
    @State private var crateVisible = false

    var body: some View {
        ZStack {
            if model.showCrateOpen && !crateVisible {
                CrateOpenView(
                    artworkNames: model.crateStack.compactMap { model.artist(for: $0)?.artwork },
                    reduceMotion: reduceMotion
                ) {
                    model.markCrateOpened()
                    crateVisible = true
                    if let track = model.currentTrack {
                        model.play(track)
                    }
                }
                .transition(.opacity)
            } else if model.showRecap {
                CrateRecapView()
            } else if model.currentTrack != nil {
                crate
            } else {
                emptyState
            }
        }
        .background {
            BlurredArtworkBackground(artworkName: backgroundArtwork)
        }
        .onAppear {
            if model.showCrateOpen {
                model.preloadCurrentClip()
            } else if let track = model.currentTrack, model.playback.currentTrackID != track.id {
                model.play(track)
            }
            if model.demoMidSwipe {
                drag = CGSize(width: 108, height: -6)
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
        .confirmationDialog("Block this artist?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                if let track = model.currentTrack, let artist = model.artist(for: track) {
                    model.block(artist)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                model.tickListenProgress()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private var backgroundArtwork: String? {
        if let track = model.currentTrack {
            return model.artist(for: track)?.artwork
        }
        if let last = model.lastCrateAction, let track = model.tracksByID[last.trackID] {
            return model.artist(for: track)?.artwork
        }
        return nil
    }

    private var crate: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: 10)
            stack
                .padding(.horizontal, 22)
            Spacer(minLength: 10)
            controlPill
                .padding(.bottom, 8)
        }
        .padding(.top, 6)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Today’s crate")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                Text("Dig deeper")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Text("\(model.recordsLeft) left")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                    .accessibilityLabel("\(model.recordsLeft) records left")
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "person.crop.circle")
                        .font(.title3)
                        .foregroundStyle(Palette.ivory)
                }
                .accessibilityLabel("Settings")
            }
        }
        .padding(.horizontal, 24)
    }

    private var stack: some View {
        let cards = Array(model.crateStack.prefix(3))
        return ZStack {
            ForEach(Array(cards.enumerated()).reversed(), id: \.element.id) { index, track in
                if let artist = model.artist(for: track) {
                    let isTop = index == 0
                    sleeveCard(track: track, artist: artist, isTop: isTop)
                        .scaleEffect(isTop ? 1 : (index == 1 ? 0.94 : 0.88))
                        .offset(
                            x: isTop ? 0 : (index == 1 ? -16 : 20),
                            y: isTop ? 0 : (index == 1 ? 16 : 30)
                        )
                        .rotationEffect(.degrees(isTop ? 0 : (index == 1 ? -6 : 7)))
                        .opacity(isTop ? 1 : (index == 1 ? 0.82 : 0.55))
                        .zIndex(Double(cards.count - index))
                        .allowsHitTesting(isTop)
                }
            }

            if let flying, let artist = model.artist(for: flying.track) {
                RecordSleeveView(
                    artworkName: artist.artwork,
                    title: flying.track.title,
                    artistName: artist.name,
                    genre: flying.track.crateGenreLabel,
                    explicit: flying.track.explicit,
                    progress: 0,
                    isPlaying: false,
                    vinylReveal: flying.dug ? 1 : 0.2,
                    stampOpacity: flying.dug ? 1 : 0,
                    showsChrome: true,
                    scrubEnabled: false,
                    onArtistTap: nil,
                    onScrub: nil
                )
                .offset(flying.offset)
                .rotationEffect(.degrees(flying.offset.width / 18))
                .transition(.identity)
                .zIndex(20)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: 340)
        .accessibilityElement(children: .contain)
    }

    private func sleeveCard(track: Track, artist: Artist, isTop: Bool) -> some View {
        let playing = model.playback.currentTrackID == track.id && model.playback.isPlaying
        let progress = model.playback.currentTrackID == track.id ? model.playback.progress : 0
        let dugProgress = min(1, max(0, drag.width / 120))
        return RecordSleeveView(
            artworkName: artist.artwork,
            title: track.title,
            artistName: artist.name,
            genre: track.crateGenreLabel,
            explicit: track.explicit,
            progress: isTop ? progress : 0,
            isPlaying: isTop && playing,
            vinylReveal: isTop ? dugProgress : 0,
            stampOpacity: isTop ? dugProgress : 0,
            showsChrome: isTop,
            scrubEnabled: isTop,
            onArtistTap: { showArtist = true },
            onScrub: { value, active in
                model.playback.setScrubbing(active)
                model.seekPlayback(to: value)
            }
        )
        .offset(isTop ? drag : .zero)
        .rotationEffect(.degrees(isTop ? Double(drag.width / 18) : 0))
        .gesture(isTop ? swipe : nil)
        .onTapGesture {
            guard isTop else { return }
            model.togglePlayback()
        }
        .contextMenu {
            Button("Report") { showReport = true }
            Button("Block artist", role: .destructive) { confirmBlock = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(track.title) by \(artist.name)")
        .accessibilityHint("Dig right, skip left, or use the actions.")
        .accessibilityAction(named: "Dig") { commit(dug: true) }
        .accessibilityAction(named: "Skip") { commit(dug: false) }
        .accessibilityAction(named: "Undo") { model.undoLastCrateAction() }
        .accessibilityAction(named: model.playback.isPlaying ? "Pause" : "Play") { model.togglePlayback() }
        .accessibilityIdentifier("todaySleeve")
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                drag = value.translation
            }
            .onEnded { value in
                if value.translation.width > 110 {
                    commit(dug: true)
                } else if value.translation.width < -110 {
                    commit(dug: false)
                } else {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        drag = .zero
                    }
                }
            }
    }

    private func commit(dug: Bool) {
        guard let track = model.currentTrack else { return }
        let direction: CGFloat = dug ? 1 : -1
        let start = drag == .zero ? CGSize(width: direction * 24, height: 0) : drag
        flying = FlyAway(track: track, dug: dug, offset: start)
        drag = .zero
        if dug {
            model.digCurrent()
        } else {
            model.skipCurrent()
        }
        let flyAnimation: Animation = reduceMotion
            ? .easeOut(duration: 0.22)
            : .spring(response: 0.36, dampingFraction: 0.84)
        withAnimation(flyAnimation) {
            flying?.offset = CGSize(width: direction * 520, height: 36)
        }
        let token = track.id
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.24 : 0.4)) {
            if flying?.track.id == token {
                flying = nil
            }
        }
    }

    private var controlPill: some View {
        let artist = model.currentTrack.flatMap { model.artist(for: $0) }
        let following = artist.map { model.follows.contains($0.id) } ?? false
        let playing = model.playback.isPlaying
        return HStack(spacing: 28) {
            Button {
                model.undoLastCrateAction()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.title3.weight(.semibold))
            }
            .disabled(model.lastCrateAction == nil)
            .opacity(model.lastCrateAction == nil ? 0.35 : 1)
            .accessibilityLabel("Undo")
            .accessibilityIdentifier("undoCrate")

            Button {
                model.togglePlayback()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.title2.weight(.bold))
            }
            .accessibilityLabel(playing ? "Pause" : "Play")

            Button {
                if let artist { model.toggleFollow(artist) }
            } label: {
                Image(systemName: following ? "person.crop.circle.badge.checkmark" : "person.badge.plus")
                    .font(.title3.weight(.semibold))
            }
            .accessibilityLabel(following ? "Following" : "Follow")
            .accessibilityIdentifier("followArtist")
        }
        .foregroundStyle(Palette.ivory)
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .undugGlass(in: Capsule())
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("No cleared picks are ready for this crate.")
                .foregroundStyle(Palette.ivory)
                .multilineTextAlignment(.center)
            if let note = model.remainingSupplyNote {
                Text(note)
                    .foregroundStyle(Palette.ivoryMuted)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(28)
    }
}

private struct FlyAway {
    var track: Track
    var dug: Bool
    var offset: CGSize
}

struct CrateRecapView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("You dug \(model.dugInFinishedCrateCount) of \(model.finishedCrateCount)")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
            let followed = model.todaysFollowedArtists()
            if followed.isEmpty {
                Text("No new follows from this crate.")
                    .foregroundStyle(Palette.ivoryMuted)
            } else {
                Text("Followed " + followed.map(\.name).joined(separator: " · "))
                    .foregroundStyle(Palette.ivory)
            }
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
            Spacer()
        }
        .padding(28)
        .accessibilityIdentifier("crateRecap")
    }
}
