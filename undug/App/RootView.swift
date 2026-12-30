import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.profile.ageBand == .under16 {
                AgeBlockedView()
            } else if !model.profile.onboardingComplete {
                OnboardingFlow()
            } else {
                MainTabView()
            }
        }
        .tint(Palette.chartreuse)
    }
}

struct AgeBlockedView: View {
    var body: some View {
        ZStack {
            UndugBackground()
            VStack(spacing: 20) {
                WordmarkView(light: true, height: 42)
                Text("undug is for listeners 16 and older.")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ivory)
                    .multilineTextAlignment(.center)
                Text("Come back when you are eligible. No listening history is kept from this check.")
                    .font(.body)
                    .foregroundStyle(Palette.ivoryMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(28)
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            TodayView(showSettings: $showSettings)
                .tabItem { Label("Today", systemImage: "opticaldisc") }
                .tag(AppTab.today)
            SavedView(showSettings: $showSettings)
                .tabItem { Label("Saved", systemImage: "bookmark") }
                .tag(AppTab.saved)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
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
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                if model.selectedTab == .today, let track = model.currentTrack, model.playback.currentTrackID == nil {
                    model.play(track)
                }
            }
        }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            model.tickListenProgress()
        }
    }
}
