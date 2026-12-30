import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmDelete = false
    @State private var showPrivacy = false
    @State private var showTerms = false
    @State private var apiURL = APIConfig.baseURL.absoluteString
    @State private var inviteCode = ""
    @State private var inviteMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    if let user = model.currentUser {
                        Text(user.username)
                        Text(user.email)
                            .foregroundStyle(.secondary)
                    }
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
                    if model.artistViewEnabled {
                        NavigationLink("Artist studio") { ArtistStudioView() }
                    }
                    if model.currentUser?.role == "listener" {
                        TextField("Artist invite code", text: $inviteCode)
                            .textInputAutocapitalization(.characters)
                        Button("Redeem invite") {
                            Task {
                                inviteMessage = await model.redeemInvite(inviteCode)
                            }
                        }
                    }
                    if let inviteMessage {
                        Text(inviteMessage).font(.footnote)
                    }
                }

                Section("Notifications") {
                    Toggle("Crate reminders", isOn: Binding(
                        get: { model.notificationsEnabled },
                        set: { model.setNotificationsEnabled($0) }
                    ))
                    Text("Sends a local reminder when a new crate is ready.")
                        .font(.footnote)
                }

                Section("Privacy and blocked artists") {
                    Toggle("Learn from listening", isOn: Binding(
                        get: { model.profile.behavioralPersonalizationEnabled },
                        set: { model.setPersonalization($0) }
                    ))
                    if model.blockedArtists.isEmpty {
                        Text("No blocked artists.")
                    }
                    ForEach(model.blockedArtists) { artist in
                        HStack {
                            Text(artist.name)
                            Spacer()
                            Button("Unblock") { model.unblock(artist) }
                        }
                    }
                }

                Section("Legal") {
                    Button("Privacy Policy") { showPrivacy = true }
                    Button("Terms of Use") { showTerms = true }
                }

                Section("Support") {
                    NavigationLink("Support and rights form") { SupportView() }
                    Text("Contact support@undug.app")
                        .font(.footnote)
                }

                #if DEBUG
                Section("API") {
                    TextField("API base URL", text: $apiURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save API URL") {
                        APIConfig.setBaseURL(apiURL)
                    }
                }
                #endif

                Section {
                    Button("Log out") { model.logOut() }
                    Button("Delete account", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Delete this account?", isPresented: $confirmDelete) {
                Button("Delete account", role: .destructive) {
                    Task { await model.deleteAccount() }
                }
            }
            .sheet(isPresented: $showPrivacy) { LegalDocumentView(kind: .privacy) }
            .sheet(isPresented: $showTerms) { LegalDocumentView(kind: .terms) }
        }
        .accessibilityIdentifier("settingsScreen")
    }
}
