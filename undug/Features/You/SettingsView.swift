import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var showEditProfile = false
    @State private var deletingAccount = false
    @State private var deleteError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Make undug yours")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Palette.ivory)
                        Text("Manage your profile, discovery, and account from one place.")
                            .font(.subheadline)
                            .foregroundStyle(Palette.sand)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                Section {
                    if let user = model.currentUser {
                        settingsRow("Email", value: user.email)
                        settingsRow("Username", value: "@\(user.username)")
                    }
                    Button {
                        showEditProfile = true
                    } label: {
                        Label("Edit profile", systemImage: "person.crop.circle")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("ACCOUNT")
                }

                Section {
                    NavigationLink {
                        TasteSettingsView()
                    } label: {
                        Label("Favorite genres", systemImage: "waveform")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                    Toggle("Learn from listening", isOn: Binding(
                        get: { model.profile.behavioralPersonalizationEnabled },
                        set: { model.setPersonalization($0) }
                    ))
                    .tint(Palette.chartreuse)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("DISCOVERY")
                }

                Section {
                    Toggle("Crate reminders", isOn: Binding(
                        get: { model.notificationsEnabled },
                        set: { model.setNotificationsEnabled($0) }
                    ))
                    .tint(Palette.chartreuse)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("NOTIFICATIONS")
                }

                Section {
                    NavigationLink {
                        BlockedArtistsSettingsView()
                    } label: {
                        Label("Blocked artists", systemImage: "hand.raised")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("PRIVACY & SAFETY")
                }

                Section {
                    NavigationLink {
                        LegalDocumentView(kind: .privacy)
                    } label: {
                        Label("Privacy policy", systemImage: "hand.raised.fill")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                    NavigationLink {
                        LegalDocumentView(kind: .terms)
                    } label: {
                        Label("Terms of use", systemImage: "doc.text")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                    NavigationLink {
                        SupportView()
                    } label: {
                        Label("Support", systemImage: "questionmark.circle")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                    settingsRow("Version", value: "0.1.0")
                        .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("ABOUT")
                }

                #if DEBUG
                Section {
                    NavigationLink("Developer") { DeveloperSettingsView() }
                        .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("DEVELOPER")
                }
                #endif

                Section {
                    Button {
                        model.logOut()
                        dismiss()
                    } label: {
                        Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        HStack(spacing: 10) {
                            if deletingAccount { ProgressView().tint(.red) }
                            Text(deletingAccount ? "Deleting account…" : "Delete account")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(deletingAccount)
                    .listRowBackground(Palette.charcoalSoft.opacity(0.82))
                } header: {
                    sectionHeader("ACCOUNT ACTIONS")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .listRowSeparatorTint(Palette.moss.opacity(0.48))
            .background { UndugBackground() }
            .foregroundStyle(Palette.ivory)
            .tint(Palette.warmHighlight)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Delete this account?", isPresented: $confirmDelete) {
                Button("Delete account", role: .destructive) {
                    Task {
                        deletingAccount = true
                        defer { deletingAccount = false }
                        do {
                            try await model.deleteAccount()
                            dismiss()
                        } catch {
                            deleteError = error.localizedDescription
                        }
                    }
                }
                .disabled(deletingAccount)
            } message: {
                Text("This permanently removes your account, saved music, profile, and artist uploads.")
            }
            .sheet(isPresented: $showEditProfile) {
                EditProfileView()
            }
            .alert("Account deletion failed", isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )) {
                Button("OK", role: .cancel) { deleteError = nil }
            } message: {
                Text(deleteError ?? "Please try again.")
            }
        }
        .accessibilityIdentifier("settingsScreen")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(Palette.sand)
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
