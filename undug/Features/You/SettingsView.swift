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
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your listening, discovery, and account.")
                            .font(.subheadline)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)

                    settingsGroup("ACCOUNT") {
                        VStack(spacing: 0) {
                            if let user = model.currentUser {
                                settingsValueRow("Email", value: user.email, icon: "envelope")
                                settingsDivider
                                settingsValueRow("Username", value: "@\(user.username)", icon: "at")
                                settingsDivider
                            }
                            settingsActionRow("Edit profile", icon: "person.crop.circle") {
                                showEditProfile = true
                            }
                        }
                    }

                    settingsGroup("DISCOVERY") {
                        VStack(spacing: 0) {
                            settingsNavigationRow("Favorite genres", icon: "waveform", subtitle: "Shape the artists in your crate") {
                                TasteSettingsView()
                            }
                            settingsDivider
                            settingsToggleRow(
                                "Learn from listening",
                                subtitle: "Use your skips and saves to tune picks",
                                icon: "sparkles",
                                isOn: Binding(
                                    get: { model.profile.behavioralPersonalizationEnabled },
                                    set: { model.setPersonalization($0) }
                                )
                            )
                        }
                    }

                    settingsGroup("NOTIFICATIONS") {
                        settingsToggleRow(
                            "Crate reminders",
                            subtitle: "A nudge when your daily crate is ready",
                            icon: "bell",
                            isOn: Binding(
                                get: { model.notificationsEnabled },
                                set: { model.setNotificationsEnabled($0) }
                            )
                        )
                    }

                    settingsGroup("PRIVACY & SAFETY") {
                        settingsNavigationRow("Blocked artists", icon: "hand.raised", subtitle: "Manage artists hidden from your feed") {
                            BlockedArtistsSettingsView()
                        }
                    }

                    settingsGroup("ABOUT") {
                        VStack(spacing: 0) {
                            settingsNavigationRow("Privacy policy", icon: "hand.raised.fill") {
                                LegalDocumentView(kind: .privacy)
                            }
                            settingsDivider
                            settingsNavigationRow("Terms of use", icon: "doc.text") {
                                LegalDocumentView(kind: .terms)
                            }
                            settingsDivider
                            settingsNavigationRow("Support", icon: "questionmark.circle") {
                                SupportView()
                            }
                            settingsDivider
                            settingsValueRow("Version", value: "0.1.0", icon: "info.circle")
                        }
                    }

                    #if DEBUG
                    settingsGroup("DEVELOPER") {
                        settingsNavigationRow("Developer", icon: "wrench.and.screwdriver") {
                            DeveloperSettingsView()
                        }
                    }
                    #endif

                    settingsGroup("ACCOUNT ACTIONS") {
                        VStack(spacing: 0) {
                            settingsActionRow("Sign out", icon: "rectangle.portrait.and.arrow.right") {
                                model.logOut()
                                dismiss()
                            }
                            settingsDivider
                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                HStack(spacing: 12) {
                                    settingsIcon("trash", color: Color(red: 0.94, green: 0.38, blue: 0.34))
                                    Text(deletingAccount ? "Deleting account…" : "Delete account")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color(red: 1, green: 0.48, blue: 0.43))
                                    Spacer()
                                    if deletingAccount { ProgressView().tint(.red) }
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(deletingAccount)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background { UndugBackground() }
            .foregroundStyle(Palette.ivory)
            .tint(Palette.warmHighlight)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.warmHighlight)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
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

    private var settingsDivider: some View {
        Rectangle()
            .fill(Palette.sage.opacity(0.18))
            .frame(height: 1)
            .padding(.leading, 50)
    }

    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(Palette.sand)
            content()
                .padding(.horizontal, 12)
                .background(Palette.charcoalSoft.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func settingsIcon(_ name: String, color: Color = Palette.sand) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(Palette.moss.opacity(0.34), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func settingsValueRow(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            settingsIcon(icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(Palette.ivoryMuted)
                Text(value)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.ivory)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 58)
    }

    private func settingsActionRow(
        _ title: String,
        icon: String,
        subtitle: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                settingsIcon(icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Palette.ivory)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.ivoryMuted.opacity(0.7))
            }
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func settingsNavigationRow<Destination: View>(
        _ title: String,
        icon: String,
        subtitle: String? = nil,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                settingsIcon(icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Palette.ivory)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Palette.ivoryMuted)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.ivoryMuted.opacity(0.7))
            }
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func settingsToggleRow(
        _ title: String,
        subtitle: String,
        icon: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            settingsIcon(icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ivory)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Palette.ivoryMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(Palette.chartreuse)
        }
        .frame(minHeight: 64)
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
