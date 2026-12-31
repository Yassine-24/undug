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
        VStack(spacing: 8) {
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 6) {
                if let id = model.playback.currentTrackID, model.playableTrack(id: id) != nil {
                    PlayerBar()
                }
                glassTabBar
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 6)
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
            if tab == .dug { return system }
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
            .onAppear {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-undugFullPlayer") { expanded = true }
                #endif
            }
            .fullScreenCover(isPresented: $expanded) {
                NavigationStack {
                    if let current = active {
                        NowPlayingDetail(track: current)
                            .id(current.id)
                    } else {
                        Color.clear.onAppear { expanded = false }
                    }
                }.preferredColorScheme(.dark)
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

private struct NowPlayingDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let track: Track

    private func timestamp(_ seconds: Double) -> String {
        let value = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    @State private var showDetails = false

    var body: some View {
        @Bindable var playback = model.playback
        let sleeve = model.sleeveArt(for: track)
        let duration = playback.duration
        let elapsed = playback.progress * duration
        GeometryReader { geo in
            let edge = min(360, geo.size.width * 0.65, max(154, geo.size.height * 0.37))
            ScrollView {
                VStack(spacing: 0) {
                    Button { dismiss() } label: {
                        Capsule().fill(.white.opacity(0.48)).frame(width: 60, height: 4)
                            .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Minimize player")
                    .simultaneousGesture(DragGesture().onEnded { if $0.translation.height > 35 { dismiss() } })
                    Spacer(minLength: 12)
                    Color.clear.frame(width: edge, height: edge)
                        .overlay { SleeveMedia(sleeve: sleeve) }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.28), radius: 22, y: 14)
                        .accessibilityHidden(true)
                        .simultaneousGesture(DragGesture().onEnded { if $0.translation.height > 70 { dismiss() } })
                    Spacer(minLength: 26)
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(track.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                            if let artist = model.artist(for: track) {
                                NavigationLink {
                                    ArtistProfileView(artist: artist)
                                } label: {
                                    HStack {
                                        Text(artist.name).font(.body.weight(.medium))
                                        Image(systemName: "chevron.right").font(.caption)
                                    }.foregroundStyle(Palette.sand)
                                }
                            }
                        }
                        Spacer(minLength: 6)
                        Button { model.toggleSave(track) } label: {
                            Image(systemName: model.isSaved(track) ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 26)).frame(width: 48, height: 48)
                                .foregroundStyle(model.isSaved(track) ? Palette.chartreuse : Palette.ivory)
                        }.accessibilityLabel(model.isSaved(track) ? "Remove from Dug" : "Add to Dug")
                        Button { showDetails = true } label: {
                            Image(systemName: "ellipsis.circle").font(.system(size: 26))
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel("Track details")
                    }.padding(.bottom, 14)
                    VStack(spacing: 0) {
                        Slider(value: Binding(get: { model.playback.progress }, set: { model.seekPlayback(to: $0) }),
                               in: 0...1, onEditingChanged: { model.playback.setScrubbing($0) })
                            .tint(.white.opacity(0.85)).accessibilityLabel("Playback position")
                        HStack {
                            Text(timestamp(elapsed))
                            Spacer()
                            Text("−" + timestamp(duration - elapsed))
                        }.font(.caption.monospacedDigit()).foregroundStyle(Palette.ivoryMuted)
                    }
                    Spacer(minLength: 16)
                    HStack(spacing: 0) {
                        Button { model.seekPlayback(to: 0) } label: {
                            Image(systemName: "backward.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel("Restart clip")
                        Spacer()
                        Button { model.togglePlayback() } label: {
                            Image(systemName: model.playback.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 38))
                                .frame(width: 72, height: 72)
                        }.accessibilityLabel(model.playback.isPlaying ? "Pause" : "Play")
                        Spacer()
                        Button { model.advanceQueue() } label: {
                            Image(systemName: "forward.fill").frame(width: 44, height: 44)
                        }.disabled(!model.hasQueueNext).opacity(model.hasQueueNext ? 1 : 0.35)
                            .accessibilityLabel("Next track")
                    }.font(.system(size: 28)).padding(.horizontal, geo.size.width * 0.1)
                    Spacer(minLength: 18)
                    HStack {
                        Image(systemName: "speaker.fill")
                        Slider(value: $playback.volume, in: 0...1)
                            .tint(.white.opacity(0.8)).accessibilityLabel("Player volume")
                        Image(systemName: "speaker.wave.3.fill")
                    }.font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, geo.size.width * 0.08).padding(.bottom, 16)
                .frame(maxWidth: 560, minHeight: geo.size.height)
                .frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background {
            BlurredArtworkBackground(sleeve: sleeve)
                .overlay(LinearGradient(colors: [.gray.opacity(0.32), .black.opacity(0.28)], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityAction(.escape) { dismiss() }
        .sheet(isPresented: $showDetails) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(track.title).font(.title2.bold())
                    if let artist = model.artist(for: track) { Text(artist.name).foregroundStyle(.secondary) }
                    Divider()
                    Text([track.crateGenreLabel, track.secondaryGenre, track.explicit ? "Explicit" : nil,
                          track.unreleased ? "Unreleased" : "Released", ReleaseLabel.text(for: track.plannedReleaseDate)]
                        .compactMap { $0 }.joined(separator: " · ")).font(.subheadline.weight(.medium))
                    if !track.descriptors.isEmpty {
                        Text(track.descriptors.joined(separator: " · ")).font(.caption).foregroundStyle(Palette.ivoryMuted)
                    }
                    if !track.unreleased, let link = track.releaseURL, let url = URL(string: link), url.scheme == "https" {
                        Link("Open release ↗", destination: url).foregroundStyle(Palette.sand)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(28)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}
