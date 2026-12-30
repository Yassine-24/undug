import SwiftUI

struct OnboardingFlow: View {
    @Environment(AppModel.self) private var model
    @State private var step = 0
    @State private var genres: Set<Genre> = []
    @State private var artists: Set<String> = []
    @State private var personalization = true

    var body: some View {
        ZStack {
            (step == 0 ? Palette.ivory : Palette.charcoal).ignoresSafeArea()
            VStack(spacing: 0) {
                if step == 0 {
                    welcome
                } else if step == 1 {
                    genreStep
                } else if step == 2 {
                    artistStep
                } else {
                    personalizationStep
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: step)
    }

    private var welcome: some View {
        VStack(spacing: 24) {
            Spacer()
            WordmarkView(light: false, height: 72)
            Text("A daily crate of emerging independent music. Dig what you want to hear again.")
                .font(.body)
                .foregroundStyle(Palette.charcoal.opacity(0.72))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Spacer()
            Button {
                step = 1
            } label: {
                Text("Start listening")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(Palette.charcoal)
                    .background(Palette.warmHighlight)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .accessibilityIdentifier("startListening")
        }
    }

    private var genreStep: some View {
        onboardingChrome(title: "Favorite genres", subtitle: "Pick any that fit. You can skip and hear a mix of the pilot genres.") {
            FlowChips(genres: Genre.allCases, selected: genres) { genre in
                if genres.contains(genre) { genres.remove(genre) } else { genres.insert(genre) }
                Haptics.select()
            }
            Spacer()
            PrimaryButton(title: "Continue") { step = 2 }
            Button("Skip taste setup") {
                genres = []
                artists = []
                step = 3
            }
            .foregroundStyle(Palette.ivoryMuted)
            Button("Back") { step = 0 }
                .foregroundStyle(Palette.ivoryMuted)
                .accessibilityIdentifier("onboardingBack")
        }
    }

    private var artistStep: some View {
        onboardingChrome(title: "Artists you already like", subtitle: "Optional. These names help the first crate, and they are not treated as follows.") {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(model.catalog.artists.prefix(12)) { artist in
                        Button {
                            if artists.contains(artist.id) { artists.remove(artist.id) } else { artists.insert(artist.id) }
                            Haptics.select()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                SleeveImage(artworkName: artist.artwork, cornerRadius: 12, monogram: AppModel.monogram(artist.name))
                                    .frame(height: 110)
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Palette.ivory)
                                Text(artist.genres.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(Palette.ivoryMuted)
                            }
                            .padding(8)
                            .background(artists.contains(artist.id) ? Palette.sage.opacity(0.28) : Palette.charcoalSoft)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(artists.contains(artist.id) ? Palette.sage : Palette.moss.opacity(0.7), lineWidth: 2)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            PrimaryButton(title: "Continue") { step = 3 }
            Button("Back") { step = 1 }
                .foregroundStyle(Palette.ivoryMuted)
                .accessibilityIdentifier("onboardingBack")
        }
    }

    private var personalizationStep: some View {
        onboardingChrome(
            title: "Learn from listening",
            subtitle: "undug can use saves, follows, and revisits to shape later crates. You can change this later."
        ) {
            Toggle(isOn: $personalization) {
                Text("Use listening to personalize picks")
                    .foregroundStyle(Palette.ivory)
            }
            .tint(Palette.warmHighlight)
            .padding()
            .background(Palette.charcoalSoft)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Spacer()
            PrimaryButton(title: "Open today’s crate") {
                model.completeOnboarding(
                    genres: Array(genres),
                    artists: Array(artists),
                    personalization: personalization
                )
            }
            .accessibilityIdentifier("finishOnboarding")
            Button("Back") { step = 2 }
                .foregroundStyle(Palette.ivoryMuted)
                .accessibilityIdentifier("onboardingBack")
        }
    }

    private func onboardingChrome<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            WordmarkView(light: true, height: 28)
                .padding(.top, 12)
            Text(title)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(Palette.ivoryMuted)
            content()
        }
        .padding(24)
    }
}

struct FlowChips: View {
    var genres: [Genre]
    var selected: Set<Genre>
    var toggle: (Genre) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(genres) { genre in
                GenreChip(title: genre.title, selected: selected.contains(genre)) {
                    toggle(genre)
                }
            }
        }
    }
}
