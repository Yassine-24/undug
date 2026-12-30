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
        ZStack(alignment: .bottom) {
            Group {
                if model.selectedTab == .today {
                    TodayView(showSettings: $showSettings)
                } else {
                    DugView(showSettings: $showSettings)
                }
            }
            .padding(.bottom, 84)

            glassTabBar
                .padding(.bottom, 10)
        }
        .background(Palette.charcoal.ignoresSafeArea())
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
            get: { model.pendingArtistID != nil },
            set: { if !$0 { model.pendingArtistID = nil } }
        )) {
            if let id = model.pendingArtistID, let artist = model.artistsByID[id] {
                NavigationStack {
                    ArtistProfileView(artist: artist)
                }
            }
        }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            model.tickListenProgress()
        }
    }

    private var glassTabBar: some View {
        HStack(spacing: 8) {
            tabButton(title: "Today", system: "square.stack", tab: .today)
            tabButton(title: "Dug", system: "heart", tab: .dug)
        }
        .padding(6)
        .undugGlass(in: Capsule())
        .frame(maxWidth: 260)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 72)
    }

    private func tabButton(title: String, system: String, tab: AppTab) -> some View {
        let selected = model.selectedTab == tab
        return Button {
            model.selectedTab = tab
        } label: {
            HStack(spacing: 6) {
                Image(systemName: selected && tab == .dug ? "heart.fill" : system)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Palette.chartreuse : Palette.ivory.opacity(0.8))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(tab == .today ? "tabToday" : "tabDug")
    }
}
