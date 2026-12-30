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
    @State private var crateSettling = false
    @State private var stackLanded = false
    @State private var chromeRevealed = false
    @State private var crateFaded = false
    @State private var settleGeneration = 0

    private var stackStartPose: Bool {
        crateSettling && !stackLanded && !reduceMotion
    }

    /// Matches the risen top sleeve: 168pt, shifted up and right, tilted 6°.
    private let settleScale: CGFloat = 0.494
    private let settleOffset = CGSize(width: 10, height: -165)

    private var crateOpening: Bool {
        model.showCrateOpen && !crateVisible
    }

    var body: some View {
        ZStack {
            if model.showRecap && !crateOpening {
                CrateRecapView()
            } else if model.currentTrack != nil || crateOpening {
                crate
            } else {
                emptyState
            }
        }
        .background {
            BlurredArtworkBackground(sleeve: backgroundSleeve)
        }
        .onAppear {
            if model.showCrateOpen {
                model.preloadCurrentClip()
                model.preloadCrateArtwork()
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

    private var backgroundSleeve: SleeveArt? {
        if let track = model.currentTrack {
            return model.sleeveArt(for: track)
        }
        if let last = model.lastCrateAction, let track = model.tracksByID[last.trackID] {
            return model.sleeveArt(for: track)
        }
        return nil
    }

    private var crate: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: 10)
            ZStack {
                stack
                    .scaleEffect(stackStartPose ? settleScale : 1)
                    .offset(stackStartPose ? settleOffset : .zero)
                    .rotationEffect(.degrees(stackStartPose ? 6 : 0))
                    .opacity(stackOpacity)
                    .allowsHitTesting(!crateOpening)
                    .accessibilityHidden(crateOpening)
                    .zIndex(crateSettling ? 2 : 0)
                if crateOpening {
                    CrateOpenView(
                        sleeves: model.crateStack.map { model.sleeveArt(for: $0) },
                        reduceMotion: reduceMotion,
                        sleevesHidden: false,
                        onRiseFinished: { beginCrateSettle(skip: false) },
                        onSkip: { beginCrateSettle(skip: true) }
                    )
                    .opacity(crateFaded ? 0 : 1)
                    .allowsHitTesting(!crateSettling)
                    .zIndex(1)
                }
                if crateSettling {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { finishCrateSettle(animated: true) }
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: 340, maxHeight: .infinity)
            .padding(.horizontal, 22)
            Spacer(minLength: 10)
            controlPill
                .padding(.bottom, 8)
                .opacity(crateOpening ? 0 : 1)
                .allowsHitTesting(!crateOpening)
        }
        .padding(.top, 6)
    }

    private var stackOpacity: Double {
        if !crateOpening { return 1 }
        if !crateSettling { return 0 }
        return 1
    }

    private func beginCrateSettle(skip: Bool) {
        guard crateOpening, !crateSettling else { return }
        settleGeneration += 1
        let generation = settleGeneration
        let quick = skip || reduceMotion

        // Pose the real card on the risen sleeve before anything fades.
        // Animating this flag would interpolate from the hidden full-size card.
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            crateSettling = true
            stackLanded = false
            chromeRevealed = false
            crateFaded = false
        }

        // Let the posed card commit for a frame before the spring, or SwiftUI
        // interpolates from the hidden full-size card.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard generation == settleGeneration, crateOpening else { return }
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.28)) {
                    stackLanded = true
                    chromeRevealed = true
                    crateFaded = true
                }
            } else if quick {
                withAnimation(.easeOut(duration: 0.22)) {
                    stackLanded = true
                    chromeRevealed = true
                    crateFaded = true
                }
            } else {
                withAnimation(.spring(response: 0.56, dampingFraction: 0.84)) {
                    stackLanded = true
                }
                withAnimation(.easeOut(duration: 0.34)) {
                    crateFaded = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                    guard generation == settleGeneration, crateSettling else { return }
                    withAnimation(.easeOut(duration: 0.22)) {
                        chromeRevealed = true
                    }
                }
            }
        }

        let duration = reduceMotion ? 0.4 : (quick ? 0.32 : 0.72)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            guard generation == settleGeneration else { return }
            finishCrateSettle(animated: false)
        }
    }

    private func finishCrateSettle(animated: Bool) {
        guard crateOpening else { return }
        settleGeneration += 1
        let apply = {
            stackLanded = true
            chromeRevealed = true
            crateFaded = true
            model.markCrateOpened()
            crateVisible = true
            crateSettling = false
        }
        if animated {
            withAnimation(.easeOut(duration: 0.2), apply)
        } else {
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap, apply)
        }
        if let track = model.currentTrack {
            model.play(track)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                WordmarkView(light: true, height: 22)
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
            Text("Today’s crate · \(model.recordsLeft) left")
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .accessibilityLabel("Today’s crate, \(model.recordsLeft) records left")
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
                        .scaleEffect(isTop ? 1 : (index == 1 ? 0.96 : 0.92))
                        .offset(y: isTop ? 0 : (index == 1 ? -22 : -40))
                        .opacity(stackStartPose && !isTop ? 0 : (isTop ? 1 : (index == 1 ? 0.88 : 0.62)))
                        .zIndex(Double(cards.count - index))
                        .allowsHitTesting(isTop)
                }
            }

            if let flying, let artist = model.artist(for: flying.track) {
                RecordSleeveView(
                    sleeve: model.sleeveArt(for: flying.track),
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
            sleeve: model.sleeveArt(for: track),
            title: track.title,
            artistName: artist.name,
            genre: track.crateGenreLabel,
            explicit: track.explicit,
            progress: isTop ? progress : 0,
            isPlaying: isTop && playing,
            vinylReveal: isTop ? dugProgress : 0,
            stampOpacity: isTop ? dugProgress : 0,
            showsChrome: isTop && (!crateOpening || chromeRevealed),
            scrubEnabled: isTop,
            cornerRadius: stackStartPose && isTop ? 16.2 : 22,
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
