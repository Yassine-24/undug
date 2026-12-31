import SwiftUI

enum LegalKind {
    case privacy
    case terms

    var title: String {
        switch self {
        case .privacy: return "Privacy Policy"
        case .terms: return "Terms of Use"
        }
    }

    var bodyText: String {
        switch self {
        case .privacy:
            return """
            DRAFT Privacy Policy — for lawyer review, not a final policy.

            undug is an 18+ music discovery app. We use Resend to send verification and recovery codes to your email. We store password hashes, short-lived code digests, your email, username, your taste choices, follows, digs, skips, and listening events such as clip starts and active play time. We store this in PostgreSQL hosted on Render so the daily crate, Dug library, and moderation can work.

            We do not sell personal data. We use the data to run the service, keep accounts secure, moderate user-submitted music, and understand whether people return to dig.

            Artists may upload a 30-second clip, cover art, profile photo, background, city, profile link, and bio. Full songs are not uploaded. You can delete your account in the app. Deletion removes your account and associated listening records from our database.

            Contact: legal@undug.app
            """
        case .terms:
            return """
            DRAFT Terms of Use — for lawyer review, not a final policy.

            undug is for people 18 or older. By creating an account you confirm your age and agree to these terms and the privacy policy.

            You may dig, skip, follow, and save tracks. Artists may submit clips only if they attest that they hold the rights to the recording, artwork, and metadata. We may remove content after a report, a rights complaint, or a DMCA-style takedown request.

            You can report or block an artist. Do not upload unlawful, infringing, or intimate imagery.

            Contact: legal@undug.app
            """
        }
    }
}

struct LegalDocumentView: View {
    var kind: LegalKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(kind.bodyText)
                    .foregroundStyle(Palette.ivory)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
            }
            .background(Palette.charcoal.ignoresSafeArea())
            .navigationTitle(kind.title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
