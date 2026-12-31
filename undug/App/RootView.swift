import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var wordmarkNamespace

    var body: some View {
        ZStack {
            Group {
                if !model.signedIn {
                    AuthFlow()
                } else if model.isArtistAccount && !model.profile.onboardingComplete {
                    ArtistSetupFlow()
                } else if !model.profile.onboardingComplete {
                    OnboardingFlow()
                } else {
                    MainTabView(wordmarkNamespace: wordmarkNamespace)
                }
            }

            if model.launchAnimationPending {
                LaunchAnimationView(
                    namespace: wordmarkNamespace,
                    reduceMotion: reduceMotion,
                    holdMidFrame: ProcessInfo.processInfo.arguments.contains("-undugLaunchHold"),
                    landsInHeader: model.signedIn && model.profile.onboardingComplete,
                    onFinished: { model.finishLaunchAnimation() }
                )
                .zIndex(20)
            }
        }
        .tint(Palette.warmHighlight)
        .toolbarBackground(.hidden, for: .navigationBar)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.handleForeground()
            }
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    var wordmarkNamespace: Namespace.ID
    @State private var showSettings = false

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            if model.selectedTab != .today {
                VStack {
                    HStack {
                        WordmarkView(light: true, height: 22)
                            .matchedGeometryEffect(
                                id: "headerWordmark",
                                in: wordmarkNamespace,
                                isSource: model.launchHeaderOwnsWordmark
                            )
                            .opacity(0)
                            .padding(.leading, 22)
                            .padding(.top, 4)
                        Spacer()
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            Group {
                if model.isArtistAccount {
                    if model.selectedTab == .today {
                        TodayView(
                            showSettings: $showSettings,
                            wordmarkNamespace: wordmarkNamespace,
                            launchSettled: !model.launchAnimationPending
                        )
                    } else if model.selectedTab == .you {
                        YouView()
                    } else {
                        NavigationStack { ArtistStudioView() }
                    }
                } else if model.selectedTab == .today {
                    TodayView(
                        showSettings: $showSettings,
                        wordmarkNamespace: wordmarkNamespace,
                        launchSettled: !model.launchAnimationPending
                    )
                } else if model.selectedTab == .dug {
                    DugView(showSettings: $showSettings)
                } else {
                    YouView()
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                if let id = model.playback.currentTrackID, model.playableTrack(id: id) != nil {
                    PlayerBar()
                }
                glassTabBar
            }
            .padding(.bottom, 10)
            .opacity(model.launchAnimationPending ? 0 : 1)
        }
        .background { UndugBackground() }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: Binding(
            get: { model.pendingStudio },
            set: { model.pendingStudio = $0 }
        )) {
            NavigationStack { ArtistStudioView() }
        }
        .sheet(isPresented: Binding(
            get: { model.pendingCropDemo },
            set: { model.pendingCropDemo = $0 }
        )) {
            if let url = MediaLibrary.clipURL(named: "mira-vale-porch-light-cipher.m4a")
                ?? MediaLibrary.clipURL(named: "vela-room-small-room.m4a") {
                ClipCropView(sourceURL: url) { _, _ in
                    model.pendingCropDemo = false
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { model.pendingArtistID != nil },
            set: { if !$0 { model.pendingArtistID = nil } }
        )) {
            if let id = model.pendingArtistID, let artist = model.artistsByID[id] {
                NavigationStack {
                    ArtistProfileView(artist: artist)
                }
            }
        }
        .onChange(of: model.playback.progress) { _, _ in
            model.tickListenProgress()
        }
        .onChange(of: model.playback.activeSeconds) { _, _ in
            model.tickListenProgress()
        }
    }

    private var glassTabBar: some View {
        HStack(spacing: 8) {
            if model.isArtistAccount {
                tabButton(title: "Today", system: "square.stack", tab: .today)
                tabButton(title: "Studio", system: "music.note.house", tab: .dug)
                tabButton(title: "You", system: "person.crop.circle", tab: .you)
            } else {
                tabButton(title: "Today", system: "square.stack", tab: .today)
                tabButton(title: "Dug", system: "opticaldisc", tab: .dug)
                tabButton(title: "You", system: "person.crop.circle", tab: .you)
            }
        }
        .padding(6)
        .undugGlass(in: Capsule(), glow: model.rimGlowBoost ? 1 : 0.55)
        .frame(maxWidth: 320)
        .padding(.horizontal, 36)
    }

    private func tabButton(title: String, system: String, tab: AppTab) -> some View {
        let selected = model.selectedTab == tab
        let icon: String = {
            if tab == .dug { return "opticaldisc" }
            if tab == .you { return selected ? "person.crop.circle.fill" : "person.crop.circle" }
            return system
        }()
        return Button {
            model.selectedTab = tab
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Palette.chartreuse : Palette.sand)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(
            tab == .today ? "tabToday" :
                (tab == .dug ? (model.isArtistAccount ? "tabStudio" : "tabDug") :
                    (tab == .post ? "tabPost" : "tabYou"))
        )
    }
}

private struct PlayerBar: View {
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    private var active: Track? {
        guard let id = model.playback.currentTrackID else { return nil }
        return model.playableTrack(id: id)
    }

    var body: some View {
        if let track = active {
            HStack(spacing: 4) {
                Button { expanded = true } label: {
                    HStack(spacing: 12) {
                        SleeveMedia(sleeve: model.sleeveArt(for: track))
                            .frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.subheadline.bold())
                            Text(model.artist(for: track)?.name ?? "").font(.caption).foregroundStyle(Palette.ivoryMuted)
                        }.lineLimit(1)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.accessibilityHint("Show track details")
                controls
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.ivory)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18)))
            .padding(.horizontal, 14)
            .sheet(isPresented: $expanded) {
                NavigationStack {
                    ScrollView {
                        if let current = active {
                            VStack(spacing: 16) {
                                SleeveMedia(sleeve: model.sleeveArt(for: current))
                                    .aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 20))
                                Text(current.title).font(.title2.bold())
                                if let artist = model.artist(for: current) {
                                    NavigationLink(artist.name) { ArtistProfileView(artist: artist) }
                                }
                                Text([current.crateGenreLabel, current.explicit ? "Explicit" : nil,
                                      current.unreleased ? "Unreleased" : "Released", current.plannedReleaseDate]
                                    .compactMap { $0 }.joined(separator: " · ")).font(.subheadline)
                                if !current.descriptors.isEmpty { Text(current.descriptors.joined(separator: " · ")).font(.caption) }
                                ProgressView(value: model.playback.progress).tint(Palette.chartreuse)
                                HStack(spacing: 20) {
                                    controls
                                    Button(model.isSaved(current) ? "Dug" : "Dig") { model.toggleSave(current) }
                                }
                                if !current.unreleased, let link = current.releaseURL, let url = URL(string: link), url.scheme == "https" {
                                    Link("Open release", destination: url)
                                }
                            }.padding(24)
                        }
                    }
                    .background { UndugBackground() }
                    .foregroundStyle(Palette.ivory)
                    .toolbar { Button("Done") { expanded = false } }
                }.presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder private var controls: some View {
        Button { model.togglePlayback() } label: {
            Image(systemName: model.playback.isPlaying ? "pause.fill" : "play.fill").frame(width: 44, height: 44)
        }.accessibilityLabel(model.playback.isPlaying ? "Pause" : "Play")
        Button { model.advanceQueue() } label: {
            Image(systemName: "forward.fill").frame(width: 44, height: 44)
        }.accessibilityLabel("Next track").disabled(!model.hasQueueNext)
    }
}
