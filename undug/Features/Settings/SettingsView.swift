import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var artistCode = ""
    @State private var reviewerCode = ""
    @State private var inviteMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Listening") {
                    if let age = model.profile.ageBand {
                        Text("Age band: \(age.title)")
                    }
                    Text("Genres: \(model.profile.favoriteGenres.map(\.title).joined(separator: ", ").ifEmpty("none yet"))")
                    Toggle("Learn from listening", isOn: Binding(
                        get: { model.profile.behavioralPersonalizationEnabled },
                        set: { model.setPersonalization($0) }
                    ))
                    Text(model.profile.ageBand == .teen
                         ? "Teen personalization stays off unless you turn it on. Saves and follows stay private."
                         : "When this is off, picks use genres and follows only.")
                        .font(.footnote)
                }

                Section("Artist invite") {
                    if model.profile.ageBand?.canUpload != true {
                        Text("Artist tools require an invitation and an 18+ check.")
                    } else if model.profile.artistInviteUnlocked {
                        NavigationLink("Open artist studio") { ArtistStudioView() }
                    } else {
                        TextField("Invite code", text: $artistCode)
                            .textInputAutocapitalization(.characters)
                        Button("Unlock studio") {
                            inviteMessage = model.unlockArtist(code: artistCode)
                                ? "Studio unlocked."
                                : "That invite is not valid for this account."
                        }
                    }
                }

                Section("Reviewer") {
                    if model.profile.reviewerUnlocked {
                        NavigationLink("Open review queue") { ReviewQueueView() }
                    } else {
                        TextField("Reviewer code", text: $reviewerCode)
                            .textInputAutocapitalization(.characters)
                        Button("Unlock review queue") {
                            inviteMessage = model.unlockReviewer(code: reviewerCode)
                                ? "Review queue unlocked."
                                : "That reviewer code is not valid."
                        }
                    }
                }

                Section("Safety") {
                    NavigationLink("Support and rights form") { SupportView() }
                    Text("Blocked artists: \(model.blocked.count)")
                }

                Section("Pilot") {
                    Text("This build uses a local sample catalog. No backend keys are required.")
                    Text("Demo artist code: UNDUG-ARTIST")
                        .font(.footnote)
                    Text("Demo reviewer code: UNDUG-REVIEW")
                        .font(.footnote)
                    Button("Reset local pilot data", role: .destructive) {
                        model.resetPilot()
                        dismiss()
                    }
                }

                if let inviteMessage {
                    Section { Text(inviteMessage) }
                }
            }
            .navigationTitle("You")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String {
        isEmpty ? fallback : self
    }
}
