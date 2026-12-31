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
            .padding(.bottom, 84)

            glassTabBar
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
