import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var showSettings: Bool
    var wordmarkNamespace: Namespace.ID
    var launchSettled: Bool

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
    @State private var crossedThreshold = false
    @State private var hintNudge: CGFloat = 0
    @State private var showHistory = false
    @State private var shareTrack: Track?
    @State private var cardWidth: CGFloat = 340
    @State private var hintVisible = false

    private var stackStartPose: Bool {
        crateSettling && !stackLanded && !reduceMotion
    }

    /// Matches the risen square sleeve: 168pt, shifted up and right, tilted 6°.
    private var settleScale: CGFloat { 168 / max(cardWidth, 1) }
    private let settleOffset = CGSize(width: 10, height: -140)

    private var crateOpening: Bool {
        model.showCrateOpen && !crateVisible
    }

    var body: some View {
        ZStack {
            if model.showCrateFinish && !crateOpening {
                CrateFinishView(
                    sleeves: finishSleeves,
                    reduceMotion: reduceMotion,
                    onFinished: { model.completeCrateFinish() }
                )
            } else if model.showRecap && !crateOpening {
                CrateRecapView()
            } else if model.crateIsFinished && !crateOpening {
                crateDoneState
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
                model.preloadUpcomingClips()
                model.preloadCrateArtwork()
            } else if let track = model.currentTrack {
                model.preloadCurrentClip()
                if model.playback.currentTrackID != track.id {
                    model.playback.preload(track: track, url: model.clipURL(for: track))
                }
                model.preloadUpcomingClips()
            } else {
                model.preloadUpcomingClips()
            }
            if model.demoMidSwipe {
                drag = CGSize(width: 108, height: -6)
            }
            if model.pendingShareCard, let track = model.currentTrack {
                shareTrack = track
            }
            presentHintIfNeeded()
        }
        .task(id: hintVisible) {
            guard hintVisible else { return }
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            hintNudge = 0
            hintVisible = false
            model.markSwipeHintSeen()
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
        .sheet(isPresented: $showHistory) {
            CrateHistoryView()
        }
        .sheet(item: $shareTrack) { track in
            if let artist = model.artist(for: track) {
                ShareCardPreview(track: track, artist: artist, sleeve: model.sleeveArt(for: track))
            }
        }
        .confirmationDialog("Block this artist?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                if let track = model.currentTrack, let artist = model.artist(for: track) {
                    model.block(artist)
                }
            }
        }
        .onChange(of: model.playback.activeSeconds) { _, _ in
            model.tickListenProgress()
        }
    }

    private var finishSleeves: [SleeveArt] {
        let ids = model.dailySet?.activeIDs ?? []
        return ids.suffix(3).compactMap { id in
            guard let track = model.playableTrack(id: id) ?? model.tracksByID[id] else { return nil }
            return model.sleeveArt(for: track)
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
        GeometryReader { geo in
            VStack(spacing: 4) {
                header
                GeometryReader { stackGeo in
                    let size = cardSize(in: stackGeo.size)
                    let leftover = max(0, stackGeo.size.height - size.height)
                    let topInset = max(24, leftover * 0.5)
                    ZStack {
                    stack(cardSize: size)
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
                    if showHint {
                        hintBanner
                            .offset(y: -150)
                            .zIndex(8)
                    }
                }
                    .frame(width: size.width, height: size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, topInset)
                    .onAppear { cardWidth = size.width }
                    .onChange(of: size.width) { _, next in cardWidth = next }
                }

                controlPill
                    .opacity(crateOpening ? 0 : 1)
                    .allowsHitTesting(!crateOpening)
            }
            .padding(.top, 4)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }

    private var showHint: Bool {
        hintVisible && model.shouldShowSwipeHint && !crateOpening && model.currentTrack != nil && flying == nil
    }

    private var hintBanner: some View {
        Text("→ dig  ·  ← skip")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.charcoal)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Palette.warmHighlight)
            .clipShape(Capsule())
            .accessibilityLabel("Swipe right to dig, swipe left to skip")
            .accessibilityIdentifier("swipeHint")
    }

    private func presentHintIfNeeded() {
        guard model.shouldShowSwipeHint, !crateOpening else { return }
        hintVisible = true
        guard !reduceMotion else { return }
        hintNudge = 0
        withAnimation(.easeInOut(duration: 0.7).repeatCount(2, autoreverses: true)) {
            hintNudge = 18
        }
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

        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            crateSettling = true
            stackLanded = false
            chromeRevealed = false
            crateFaded = false
        }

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
        presentHintIfNeeded()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center) {
                WordmarkView(light: true, height: 22)
                    .matchedGeometryEffect(
                        id: "headerWordmark",
                        in: wordmarkNamespace,
                        isSource: model.launchHeaderOwnsWordmark
                    )
                    .opacity(launchSettled || model.launchWordmarkAtHeader ? 1 : 0)
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(Palette.ivory)
                }
                .accessibilityLabel("Settings")
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    crateCountLabel
                    Spacer()
                    streakLabel
                }
                VStack(alignment: .leading, spacing: 2) {
                    crateCountLabel
                    streakLabel
                }
            }
            Button("Past crates") { showHistory = true }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.ivory)
                .accessibilityIdentifier("pastCrates")
        }
        .padding(.horizontal, 22)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.height > 56, abs(value.translation.height) > abs(value.translation.width) {
                        showHistory = true
                    }
                }
        )
        .accessibilityHint("Pull down for past crates")
    }

    private var crateCountLabel: some View {
        Text("Today’s crate · \(model.recordsLeft) left")
            .font(.subheadline)
            .foregroundStyle(Palette.ivoryMuted)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .accessibilityLabel("Today’s crate, \(model.recordsLeft) records left")
    }

    @ViewBuilder
    private var streakLabel: some View {
        if model.diggingStreak > 0 {
            Text("\(model.diggingStreak) days digging")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.ivoryMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityLabel("\(model.diggingStreak) day digging streak")
        }
    }

    private func cardSize(in available: CGSize) -> CGSize {
        let sideMargin: CGFloat = 16
        let fanReserve: CGFloat = 28
        let vinylRoom: CGFloat = 24
        let maxWidth = max(0, available.width - sideMargin * 2 - fanReserve)
        let maxHeight = max(0, available.height - vinylRoom)
        let side = min(maxWidth, maxHeight)
        return CGSize(width: side, height: side)
    }

    private func stack(cardSize: CGSize) -> some View {
        let cards = Array(model.crateStack.prefix(3))
        return ZStack {
            ForEach(Array(cards.enumerated()).reversed(), id: \.element.id) { index, track in
                if let artist = model.artist(for: track) {
                    let isTop = index == 0
                    sleeveCard(track: track, artist: artist, isTop: isTop)
                        .frame(width: cardSize.width, height: cardSize.height)
                        .scaleEffect(isTop ? 1 : (index == 1 ? 0.93 : 0.86))
                        .offset(
                            x: isTop ? 0 : (index == 1 ? 28 : 48),
                            y: isTop ? 0 : (index == 1 ? -16 : -28)
                        )
                        .rotationEffect(.degrees(isTop ? 0 : (index == 1 ? 6 : 11)))
                        .opacity(stackStartPose && !isTop ? 0 : (isTop ? 1 : (index == 1 ? 0.72 : 0.46)))
                        .zIndex(Double(cards.count - index))
                        .allowsHitTesting(isTop)
                }
            }

            if let flying, let artist = model.artist(for: flying.track) {
                TallSleeveView(
                    sleeve: model.sleeveArt(for: flying.track),
                    title: flying.track.title,
                    artistName: artist.name,
                    genre: flying.track.crateGenreLabel,
                    releaseLabel: ReleaseLabel.text(for: flying.track.plannedReleaseDate),
                    explicit: flying.track.explicit,
                    progress: 0,
                    isPlaying: false,
                    vinylReveal: flying.dug ? 1 : 0.15,
                    stampOpacity: flying.dug ? 1 : 0,
                    showsChrome: true,
                    scrubEnabled: false,
                    rimGlow: flying.dug ? 1 : 0.48,
                    onArtistTap: nil,
                    onScrub: nil
                )
                .frame(width: cardSize.width, height: cardSize.height)
                .offset(flying.offset)
                .rotationEffect(.degrees(flying.offset.width / 18))
                .transition(.identity)
                .zIndex(20)
                .allowsHitTesting(false)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: cards.map(\.id))
        .accessibilityElement(children: .contain)
    }

    private func sleeveCard(track: Track, artist: Artist, isTop: Bool) -> some View {
        let playing = model.playback.currentTrackID == track.id && model.playback.isPlaying
        let progress = model.playback.currentTrackID == track.id ? model.playback.progress : 0
        let dugProgress = min(1, max(0, drag.width / 120))
        let pastThreshold = drag.width > 110
        let vinyl: CGFloat = {
            if !isTop { return 0 }
            if pastThreshold { return 0.5 }
            if playing { return 0.28 }
            return 0
        }()
        return TallSleeveView(
            sleeve: model.sleeveArt(for: track),
            title: track.title,
            artistName: artist.name,
            genre: track.crateGenreLabel,
            releaseLabel: ReleaseLabel.text(for: track.plannedReleaseDate),
            explicit: track.explicit,
            progress: isTop ? progress : 0,
            isPlaying: isTop && playing,
            vinylReveal: vinyl,
            stampOpacity: isTop ? dugProgress : 0,
            showsChrome: isTop && (!crateOpening || chromeRevealed),
            scrubEnabled: isTop,
            cornerRadius: stackStartPose && isTop ? 16.2 : 28,
            rimGlow: isTop && (pastThreshold || model.rimGlowBoost) ? 1 : 0.48,
            onArtistTap: { showArtist = true },
            onScrub: { value, active in
                model.playback.setScrubbing(active)
                model.seekPlayback(to: value)
            }
        )
        .offset(x: isTop ? drag.width + hintNudge : 0, y: isTop ? drag.height : 0)
        .rotationEffect(.degrees(isTop ? Double((drag.width + hintNudge) / 18) : 0))
        .gesture(isTop ? swipe : nil)
        .onTapGesture {
            guard isTop else { return }
            model.togglePlayback()
        }
        .contextMenu {
            Button("Share sleeve") { shareTrack = track }
            Button("Report") { showReport = true }
            Button("Block artist", role: .destructive) { confirmBlock = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(track.title) by \(artist.name)")
        .accessibilityHint("Dig right, skip left, or use the actions.")
        .accessibilityAction(named: "Dig") { commit(dug: true) }
        .accessibilityAction(named: "Skip") { commit(dug: false) }
        .accessibilityAction(named: "Undo") { model.undoLastCrateAction() }
        .accessibilityAction(named: "Open artist") { showArtist = true }
        .accessibilityAction(named: "Share sleeve") { shareTrack = track }
        .accessibilityAction(named: model.playback.isPlaying ? "Pause" : "Play") { model.togglePlayback() }
        .accessibilityIdentifier("todaySleeve")
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                model.crateGestureActive = true
                drag = value.translation
                let crossed = abs(value.translation.width) > 110
                if crossed && !crossedThreshold {
                    crossedThreshold = true
                    Haptics.tick()
                } else if !crossed {
                    crossedThreshold = false
                }
            }
            .onEnded { value in
                model.crateGestureActive = false
                crossedThreshold = false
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
        model.markSwipeHintSeen()
        hintVisible = false
        hintNudge = 0
        let direction: CGFloat = dug ? 1 : -1
        let start = drag == .zero ? CGSize(width: direction * 24, height: 0) : drag
        flying = FlyAway(track: track, dug: dug, offset: start)
        drag = .zero
        if dug {
            Haptics.thump()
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
                if let artist {
                    model.toggleFollow(artist)
                }
            } label: {
                Image(systemName: following ? "checkmark.circle.fill" : "person.badge.plus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(following ? Palette.warmHighlight : Palette.ivory)
            }
            .accessibilityLabel(following ? "Following" : "Follow")
            .accessibilityIdentifier("followArtist")

            Button {
                shareTrack = model.currentTrack
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.title3.weight(.semibold))
            }
            .accessibilityLabel("Share sleeve")
            .accessibilityIdentifier("shareSleeveButton")
        }
        .foregroundStyle(Palette.ivory)
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .undugGlass(in: Capsule(), glow: (drag.width > 110 || model.rimGlowBoost) ? 1 : 0.55)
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

    private var crateDoneState: some View {
        VStack(spacing: 16) {
            Text("Crate done")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
            Text("Come back tomorrow for a new crate.")
                .foregroundStyle(Palette.ivoryMuted)
            Button("See recap") {
                model.showRecap = true
            }
            .font(.headline)
            .foregroundStyle(Palette.warmHighlight)
            .accessibilityIdentifier("openCrateRecap")
            if model.usesRemoteCatalog {
                Button("Keep digging") {
                    Task { await model.requestExtras() }
                }
                .font(.headline)
                .foregroundStyle(Palette.ivory)
                .accessibilityIdentifier("requestExtras")
            }
        }
        .padding(28)
        .accessibilityIdentifier("crateDone")
    }
}

private struct FlyAway {
    var track: Track
    var dug: Bool
    var offset: CGSize
}
