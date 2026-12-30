import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmDelete = false
    @State private var showEditProfile = false

    var body: some View {
        NavigationStack {
            List {
                Section("Account") {
                    if let user = model.currentUser {
                        settingsRow("Email", value: user.email)
                        settingsRow("Username", value: "@\(user.username)")
                    }
                    Button("Edit profile") { showEditProfile = true }
                    if model.canToggleArtistView {
                        Picker("View", selection: Binding(
                            get: { model.artistViewEnabled },
                            set: { model.setArtistView($0) }
                        )) {
                            Text("Listener").tag(false)
                            Text("Artist").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("viewToggle")
                    }
                    if model.currentUser?.role == "listener" {
                        NavigationLink("Artist invite") { ArtistInviteSettingsView() }
                    }
                    if model.artistViewEnabled {
                        NavigationLink("Artist studio") { ArtistStudioView() }
                    }
                }

                Section("Profile") {
                    NavigationLink("Taste") { TasteSettingsView() }
                    Button("Photo and bio") { showEditProfile = true }
                }

                Section("Listening") {
                    Toggle("Learn from listening", isOn: Binding(
                        get: { model.profile.behavioralPersonalizationEnabled },
                        set: { model.setPersonalization($0) }
                    ))
                }

                Section("Notifications") {
                    Toggle("Crate reminders", isOn: Binding(
                        get: { model.notificationsEnabled },
                        set: { model.setNotificationsEnabled($0) }
                    ))
                }

                Section("Privacy & Safety") {
                    NavigationLink("Blocked artists") { BlockedArtistsSettingsView() }
                }

                Section("About") {
                    NavigationLink("Privacy Policy") { LegalDocumentView(kind: .privacy) }
                    NavigationLink("Terms of Use") { LegalDocumentView(kind: .terms) }
                    NavigationLink("Support") { SupportView() }
                    settingsRow("Version", value: "0.1.0")
                }

                #if DEBUG
                Section {
                    NavigationLink("Developer") { DeveloperSettingsView() }
                }
                #endif

                Section {
                    Button("Sign out") { model.logOut() }
                }

                Section {
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                }
            }
            .scrollContentBackground(.hidden)
            .background { UndugBackground() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Delete this account?", isPresented: $confirmDelete) {
                Button("Delete account", role: .destructive) {
                    Task { await model.deleteAccount() }
                }
            }
            .sheet(isPresented: $showEditProfile) {
                EditProfileView()
            }
        }
        .accessibilityIdentifier("settingsScreen")
    }

    private func settingsRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

private struct ArtistInviteSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var inviteCode = ""
    @State private var inviteMessage: String?

    var body: some View {
        Form {
            TextField("Invite code", text: $inviteCode)
                .textInputAutocapitalization(.characters)
            Button("Redeem") {
                Task { inviteMessage = await model.redeemInvite(inviteCode) }
            }
            if let inviteMessage {
                Text(inviteMessage).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background { UndugBackground() }
        .navigationTitle("Artist invite")
    }
}

private struct TasteSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var genres: Set<Genre> = []

    var body: some View {
        Form {
            ForEach(Genre.allCases) { genre in
                Button {
                    if genres.contains(genre) { genres.remove(genre) } else { genres.insert(genre) }
                    model.setFavoriteGenres(Array(genres))
                } label: {
                    HStack {
                        Text(genre.title)
                            .foregroundStyle(Palette.ivory)
                        Spacer()
                        if genres.contains(genre) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Palette.warmHighlight)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { UndugBackground() }
        .navigationTitle("Taste")
        .onAppear { genres = Set(model.profile.favoriteGenres) }
    }
}

private struct BlockedArtistsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if model.blockedArtists.isEmpty {
                Text("No blocked artists.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.blockedArtists) { artist in
                HStack {
                    Text(artist.name)
                    Spacer()
                    Button("Unblock") { model.unblock(artist) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { UndugBackground() }
        .navigationTitle("Blocked artists")
    }
}

#if DEBUG
private struct DeveloperSettingsView: View {
    @State private var apiURL = APIConfig.baseURL.absoluteString

    var body: some View {
        Form {
            TextField("API base URL", text: $apiURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save API URL") {
                APIConfig.setBaseURL(apiURL)
            }
        }
        .scrollContentBackground(.hidden)
        .background { UndugBackground() }
        .navigationTitle("Developer")
    }
}
#endif
