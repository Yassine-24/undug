import SwiftUI

struct AuthFlow: View {
    @Environment(AppModel.self) private var model
    @State private var mode: Mode = .welcome
    @State private var email = ""
    @State private var username = ""
    @State private var password = ""
    @State private var ageConfirmed = false
    @State private var showPrivacy = false
    @State private var showTerms = false
    @State private var busy = false
    #if DEBUG
    @State private var showAPISettings = false
    @State private var apiURL = APIConfig.baseURL
    #endif

    private enum Mode { case welcome, signup, login, reset }

    var body: some View {
        ZStack {
            UndugBackground()
            VStack(alignment: .leading, spacing: 16) {
                WordmarkView(light: true, height: 32)
                    .padding(.top, 12)
                switch mode {
                case .welcome:
                    welcome
                case .signup:
                    signup
                case .login:
                    login
                case .reset:
                    reset
                }
                if let error = model.lastError {
                    Text(error)
                        .foregroundStyle(Palette.ivoryMuted)
                        .accessibilityIdentifier("authError")
                }
                Spacer()
            }
            .padding(24)
        }
        .sheet(isPresented: $showPrivacy) { LegalDocumentView(kind: .privacy) }
        .sheet(isPresented: $showTerms) { LegalDocumentView(kind: .terms) }
        #if DEBUG
        .sheet(isPresented: $showAPISettings, onDismiss: {
            if apiURL != APIConfig.baseURL {
                apiURL = APIConfig.baseURL
                model.lastError = nil
            }
        }) { APISettingsSheet() }
        #endif
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("A daily crate of emerging independent music.")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.ivory)
            Text("undug is for listeners 18 and older.")
                .foregroundStyle(Palette.ivoryMuted)
            Spacer()
            PrimaryButton(title: "Create account") { mode = .signup }
                .accessibilityIdentifier("createAccount")
            Button("Log in") { mode = .login }
                .foregroundStyle(Palette.warmHighlight)
                .accessibilityIdentifier("goToLogin")
            #if DEBUG
            Button("API: \(apiURL.host ?? apiURL.absoluteString)") { showAPISettings = true }
                .font(.footnote)
                .foregroundStyle(Palette.ivoryMuted)
                .accessibilityIdentifier("openAPISettings")
            #endif
        }
    }

    private var signup: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create account")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
            field("Email", text: $email, id: "signupEmail")
            field("Username", text: $username, id: "signupUsername")
            SecureField("Password", text: $password)
                .textContentType(.newPassword)
                .padding()
                .background(Palette.charcoalSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("signupPassword")
            Toggle(isOn: $ageConfirmed) {
                Text("I confirm I am 18 or older and agree to the Terms and Privacy Policy")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivory)
            }
            .tint(Palette.warmHighlight)
            .accessibilityIdentifier("ageConfirm")
            HStack {
                Button("Terms") { showTerms = true }
                Button("Privacy Policy") { showPrivacy = true }
            }
            .font(.footnote)
            PrimaryButton(title: busy ? "Creating…" : "Sign up") {
                Task { await submitSignup() }
            }
            .disabled(!ageConfirmed || busy)
            .accessibilityIdentifier("submitSignup")
            Button("Back") { mode = .welcome }
                .foregroundStyle(Palette.ivoryMuted)
        }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Log in")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
            field("Email", text: $email, id: "loginEmail")
            SecureField("Password", text: $password)
                .padding()
                .background(Palette.charcoalSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("loginPassword")
            PrimaryButton(title: busy ? "Signing in…" : "Log in") {
                Task { await submitLogin() }
            }
            .accessibilityIdentifier("submitLogin")
            Button("Forgot password") { mode = .reset }
                .foregroundStyle(Palette.warmHighlight)
            Button("Back") { mode = .welcome }
                .foregroundStyle(Palette.ivoryMuted)
        }
    }

    private var reset: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reset password")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ivory)
            Text("We’ll record a reset request for this email. Check with support if you need the next step during the pilot.")
                .foregroundStyle(Palette.ivoryMuted)
            field("Email", text: $email, id: "resetEmail")
            PrimaryButton(title: "Request reset") {
                Task {
                    busy = true
                    await model.requestPasswordReset(email: email)
                    busy = false
                }
            }
            Button("Back") { mode = .login }
                .foregroundStyle(Palette.ivoryMuted)
        }
    }

    private func field(_ title: String, text: Binding<String>, id: String) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding()
            .background(Palette.charcoalSoft)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityIdentifier(id)
    }

    private func submitSignup() async {
        busy = true
        await model.signUp(email: email, username: username, password: password, ageConfirmed: ageConfirmed)
        busy = false
    }

    private func submitLogin() async {
        busy = true
        await model.logIn(email: email, password: password)
        busy = false
    }
}
