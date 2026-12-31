import SwiftUI

struct OnboardingFlow: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @FocusState private var searching: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var artistHeight: CGFloat = 90
    @State private var step = 0
    @State private var genres: Set<Genre> = []
    @State private var artists: Set<String> = []
    @State private var personalization = true

    private struct Draft: Codable, Equatable {
        let step: Int
        let genres: Set<Genre>
        let artists: Set<String>
        let personalization: Bool
    }
    private var draft: Draft { Draft(step: step, genres: genres, artists: artists, personalization: personalization) }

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
        .task(id: model.currentUser?.id) {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-undugGenrePreview") { step = 1; genres = [.rap, .rnb]; return }
            if ProcessInfo.processInfo.arguments.contains("-undugArtistPreview") { step = 2; genres = [.rap, .rnb]; return }
            #endif
            guard let id = model.currentUser?.id, let data = UserDefaults.standard.data(forKey: "taste." + id),
                  let saved = try? JSONDecoder().decode(Draft.self, from: data) else { return }
            step = saved.step
            genres = saved.genres
            artists = saved.artists
            personalization = saved.personalization
        }
        .onChange(of: draft) { _, value in
            guard let id = model.currentUser?.id else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "taste." + id)
        }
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
        onboardingChrome(title: "Your sound", subtitle: "Pick the genres you love. We’ll use them to shape your first crate.") {
            ScrollView {
                FlowChips(genres: Genre.allCases, selected: genres) { genre in
                    if genres.contains(genre) { genres.remove(genre) } else { genres.insert(genre) }
                    Haptics.select()
                }
            }
            PrimaryButton(title: "Continue") { step = 2 }
            Button("Skip taste setup") {
                genres = []
                artists = []
                step = 3
            }
            .foregroundStyle(Palette.ivoryMuted)
            .frame(maxWidth: .infinity, minHeight: 36)
        }
    }

    private var artistStep: some View {
        onboardingChrome(title: "Artists you like", subtitle: "Choose familiar sounds to guide your picks. This won’t follow anyone.") {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search all artists", text: $search).autocorrectionDisabled().focused($searching)
                if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search") }
            }
            .padding(14).background(Palette.charcoalSoft, in: Capsule()).foregroundStyle(Palette.ivory)
            Text("\(artists.count) selected · \(genres.isEmpty ? "All genres" : "Your genres first")")
                .font(.caption.weight(.medium)).foregroundStyle(Palette.sand)
            ScrollView {
                let matches = TasteDirectory.matches(genres, search: search.trimmingCharacters(in: .whitespacesAndNewlines), selected: [])
                if matches.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(matches) { artist in
                        let picked = artists.contains(artist.id)
                        Button {
                            if !artists.insert(artist.id).inserted { artists.remove(artist.id) }
                            Haptics.select()
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(artist.name).font(.subheadline.bold())
                                    .lineLimit(2).minimumScaleFactor(0.8)
                                Text(artist.genres.joined(separator: " · ")).font(.caption)
                                    .lineLimit(2).foregroundStyle(picked ? Palette.charcoal : Palette.ivoryMuted)
                            }
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: artistHeight)
                            .foregroundStyle(picked ? Palette.charcoal : Palette.ivory)
                            .background(picked ? Palette.warmHighlight : Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
            }.scrollDismissesKeyboard(.interactively)
            PrimaryButton(title: "Continue") { searching = false; step = 3 }
        }
    }

    private var personalizationStep: some View {
        onboardingChrome(
            title: "Make it yours",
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
            if let error = model.lastError { Text(error).font(.footnote).foregroundStyle(Palette.sand) }
            PrimaryButton(title: model.savingTaste ? "Saving…" : "Open today’s crate") {
                model.completeOnboarding(
                    genres: Array(genres),
                    artists: Array(artists),
                    personalization: personalization
                )
            }
            .disabled(model.savingTaste)
            .accessibilityIdentifier("finishOnboarding")
        }
    }

    private func onboardingChrome<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button { searching = false; step = max(0, step - 1) } label: {
                    Image(systemName: "chevron.left").font(.headline)
                        .frame(width: 44, height: 44)
                        .background(Palette.charcoalSoft, in: Circle())
                }
                .foregroundStyle(Palette.ivory)
                .accessibilityLabel("Back")
                .accessibilityIdentifier("onboardingBack")
                Spacer()
                WordmarkView(light: true, height: 26)
                Spacer()
                Text("\(step) / 3").font(.caption.bold().monospacedDigit()).foregroundStyle(Palette.sand)
            }
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { index in
                    Capsule().fill(index <= step ? Palette.warmHighlight : Palette.charcoalSoft).frame(height: 3)
                }
            }.accessibilityHidden(true)
            if !searching {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Palette.ivory)
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(Palette.ivoryMuted)
            }
            content()
        }
        .padding(24)
    }
}

struct FlowChips: View {
    var genres: [Genre]
    var selected: Set<Genre>
    var toggle: (Genre) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
            ForEach(genres) { genre in
                GenreChip(title: genre.title, selected: selected.contains(genre)) {
                    toggle(genre)
                }
            }
        }
    }
}
