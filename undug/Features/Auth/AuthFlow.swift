import SwiftUI
import UIKit

struct AuthFlow: View {
    @Environment(AppModel.self) private var model
    @State private var mode: Mode = .welcome
    @State private var email = ""
    @State private var username = ""
    @State private var password = ""
    @State private var ageConfirmed = false
    @State private var role = "listener"
    @State private var showPrivacy = false
    @State private var showTerms = false
    @State private var busy = false

    @State private var code = ""
    @State private var invite = ""
    @State private var sentTo = ""
    @State private var resendAt = Date.distantPast

    private enum Mode { case welcome, signup, login, reset }

    var body: some View {
        ZStack {
            UndugBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    WordmarkView(light: true, height: 32)
                        .padding(.bottom, mode == .welcome ? 48 : 30)
                        .padding(.top, 12)

                    if mode != .welcome {
                        Button {
                            mode = .welcome
                            model.lastError = nil
                        } label: {
                            Label("Back", systemImage: "arrow.left")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.ivoryMuted)
                                .frame(minHeight: 44)
                        }
                        .padding(.bottom, 14)
                    }

                    Group {
                        switch mode {
                        case .welcome: welcome
                        case .signup: signup
                        case .login: login
                        case .reset: reset
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let error = model.lastError {
                        Text(error)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Palette.warmHighlight)
                            .padding(.top, 14)
                            .accessibilityIdentifier("authError")
                    }
                }
                .frame(maxWidth: 460, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.bottom, 34)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showPrivacy) { LegalDocumentView(kind: .privacy) }
        .sheet(isPresented: $showTerms) { LegalDocumentView(kind: .terms) }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.caption.weight(.bold))
                Text("INDEPENDENT MUSIC, DAILY")
                    .font(.caption.weight(.bold))
                    .tracking(1.3)
            }
            .foregroundStyle(Palette.chartreuse)
            .padding(.bottom, 15)

            Text("Find your next favorite artist.")
                .font(.system(size: 35, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ivory)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)

            Text("Open a fresh crate of emerging independent music, picked for your sound.")
                .font(.body)
                .foregroundStyle(Palette.ivoryMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 30)

            PrimaryButton(title: "Create an account") { beginSignup() }
                .accessibilityIdentifier("createAccount")

            HStack(spacing: 12) {
                Rectangle().fill(Palette.sage.opacity(0.24)).frame(height: 1)
                Text("ALREADY HERE?")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(Palette.ivoryMuted)
                    .fixedSize()
                Rectangle().fill(Palette.sage.opacity(0.24)).frame(height: 1)
            }
            .padding(.vertical, 18)

            Button { beginLogin() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle")
                    Text("Log in to your account")
                        .font(.headline)
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(Palette.ivory)
                .padding(.horizontal, 17)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Palette.charcoalSoft.opacity(0.9), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Palette.sage.opacity(0.24), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("goToLogin")
            .padding(.bottom, 22)

            Label("For listeners and artists 18 or older", systemImage: "checkmark.shield")
                .font(.caption)
                .foregroundStyle(Palette.ivoryMuted)
        }
    }

    private var signup: some View {
        VStack(alignment: .leading, spacing: 13) {
            authHeading("Create your account", subtitle: "Join undug to find music or share your own.")
            field("Email", text: $email, id: "signupEmail")
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
            codeEntry
            field("Username", text: $username, id: "signupUsername")
                .textContentType(.username)

            VStack(alignment: .leading, spacing: 8) {
                Text("I’m joining as")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.ivoryMuted)
                Picker("I am a", selection: $role) {
                    Text("Listener").tag("listener")
                    Text("Artist").tag("artist")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("signupRole")
            }

            if role == "artist" { field("Artist invitation", text: $invite, id: "artistInvite") }
            passwordField("Choose a password", id: "signupPassword", contentType: .newPassword)

            Toggle(isOn: $ageConfirmed) {
                Text("I’m 18 or older and agree to the Terms and Privacy Policy.")
                    .font(.footnote)
                    .foregroundStyle(Palette.ivory)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(Palette.chartreuse)
            .accessibilityIdentifier("ageConfirm")

            HStack(spacing: 18) {
                Button("Terms") { showTerms = true }
                Button("Privacy Policy") { showPrivacy = true }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.warmHighlight)
            .padding(.vertical, 1)

            PrimaryButton(title: busy ? "Creating account…" : "Create account") {
                Task { await submitSignup() }
            }
            .disabled(!ageConfirmed || busy || sentTo != email || code.count != 6)
            .opacity(!ageConfirmed || busy || sentTo != email || code.count != 6 ? 0.62 : 1)
            .accessibilityIdentifier("submitSignup")

            accountSwitch(prompt: "Already have an account?", actionTitle: "Log in") { beginLogin() }
                .padding(.top, 5)
        }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 13) {
            authHeading("Welcome back", subtitle: "Log in to open your crate and pick up where you left off.")
            field("Username or email", text: $email, id: "loginEmail")
                .textContentType(.username)
            passwordField("Password", id: "loginPassword", contentType: .password)

            HStack {
                Spacer()
                Button("Forgot password?") { if !email.contains("@") { email = "" }; mode = .reset; model.lastError = nil }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.warmHighlight)
                    .frame(minHeight: 38)
            }
            .padding(.top, -10)

            PrimaryButton(title: busy ? "Logging in…" : "Log in") {
                Task { await submitLogin() }
            }
            .disabled(busy)
            .opacity(busy ? 0.68 : 1)
            .accessibilityIdentifier("submitLogin")

            accountSwitch(prompt: "New to undug?", actionTitle: "Create an account") { beginSignup() }
                .padding(.top, 5)
        }
    }

    private var reset: some View {
        VStack(alignment: .leading, spacing: 13) {
            authHeading("Reset password", subtitle: "Enter the email connected to your undug account.")
            Text("Use the code in your inbox to choose a new password.")
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .fixedSize(horizontal: false, vertical: true)
            field("Email", text: $email, id: "resetEmail")
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
            codeEntry
            passwordField("New password", id: "resetPassword", contentType: .newPassword)
            PrimaryButton(title: "Reset password") {
                Task {
                    busy = true
                    defer { busy = false }
                    do {
                        try await APIClient.shared.reset(email: email, code: code, password: password)
                        beginLogin()
                    } catch { model.lastError = error.localizedDescription }
                }
            }.disabled(busy || sentTo != email || code.count != 6)
        }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = max(0, Int(ceil(resendAt.timeIntervalSince(context.date))))
                Button(seconds > 0 ? "Resend in \(seconds)s" : (sentTo.isEmpty ? "Email me a code" : "Resend code")) {
                    let address = email
                    Task {
                        busy = true
                        defer { busy = false }
                        do {
                            if mode == .reset { try await APIClient.shared.requestReset(email: address) }
                            else { try await APIClient.shared.requestSignup(address) }
                            sentTo = address
                            code = ""
                            resendAt = Date().addingTimeInterval(60)
                            model.lastError = nil
                        } catch { model.lastError = error.localizedDescription }
                    }
                }.disabled(seconds > 0 || busy || !email.contains("@"))
            }
            if !sentTo.isEmpty && sentTo == email {
                Text("Check your inbox. This code expires in 10 minutes.")
                    .font(.caption).foregroundStyle(Palette.ivoryMuted)
                field("Six-digit email code", text: $code, id: "emailCode")
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    .onChange(of: code) { _, value in code = String(value.filter(\.isNumber).prefix(6)) }
            }
        }.onDisappear { code = ""; sentTo = ""; resendAt = .distantPast }
    }

    private func authHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 31, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ivory)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Palette.ivoryMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 12)
    }

    private func accountSwitch(prompt: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            Text(prompt)
                .foregroundStyle(Palette.ivoryMuted)
            Button(actionTitle, action: action)
                .fontWeight(.bold)
                .foregroundStyle(Palette.warmHighlight)
                .accessibilityIdentifier("authAlternateAction")
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func field(_ title: String, text: Binding<String>, id: String) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 15)
            .frame(minHeight: 52)
            .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Palette.sage.opacity(0.18), lineWidth: 1)
            }
            .accessibilityIdentifier(id)
    }

    private func passwordField(_ title: String, id: String, contentType: UITextContentType) -> some View {
        SecureField(title, text: $password)
            .textContentType(contentType)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 15)
            .frame(minHeight: 52)
            .background(Palette.charcoalSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Palette.sage.opacity(0.18), lineWidth: 1)
            }
            .accessibilityIdentifier(id)
    }

    private func beginLogin() {
        mode = .login
        model.lastError = nil
    }

    private func beginSignup() {
        mode = .signup
        model.lastError = nil
    }

    private func submitSignup() async {
        busy = true
        await model.signUp(email: email, username: username, password: password, ageConfirmed: ageConfirmed, role: role, code: code, invite: invite)
        busy = false
    }

    private func submitLogin() async {
        busy = true
        await model.logIn(email: email, password: password)
        busy = false
    }
}
