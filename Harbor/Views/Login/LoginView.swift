import OSLog
import SwiftUI

struct LoginView: View {
    @ObservedObject private var auth = AuthStore.shared
    @Environment(\.locale) private var locale
    private static let diagnostics = Logger(subsystem: "site.harbor.ios", category: "launch")

    @State private var email = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
            && !isBusy
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            LinearGradient(
                colors: [Theme.accent.opacity(0.16), .clear],
                startPoint: .top, endPoint: .center
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 26) {
                    HStack {
                        HarborWordmark(compact: true)
                            .accessibilityIdentifier("harbor.login.wordmark")
                        Spacer(minLength: 12)
                        HarborProfileButton()
                        HarborLanguagePicker()
                            .padding(.horizontal, 9)
                            .frame(minHeight: Theme.touchTarget)
                            .harborControlSurface()
                    }
                    header
                    form
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .harborFont(.footnote)
                            .foregroundColor(.orange)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12))
                    }
                    footnote
                }
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
                .id(locale.identifier)
                .padding(.horizontal, 24)
                .padding(.vertical, 28)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            Self.diagnostics.info("Signed-out login screen appeared")
            AnalyticsService.shared.setCurrentScreen(.login, screenClass: "LoginView")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(HarborLocalization.text("Your watchlist.\nYour streams. One harbor."))
                .harborFont(.page)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("harbor.login.heading")
            Text(HarborLocalization.text("Sign in with Stremio to sync your library and installed addons."))
                .harborFont(.secondary)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 18)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(HarborLocalization.text("STREMIO ACCOUNT"))
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.8)
                .foregroundColor(Theme.textSecondary)

            TextField(HarborLocalization.text("Email"), text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding()
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.border, lineWidth: 1))

            SecureField(HarborLocalization.text("Password"), text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit { submit() }
                .padding()
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(Theme.border, lineWidth: 1))

            Button(action: submit) {
                HStack {
                    if isBusy {
                        ProgressView().tint(Theme.onAccent)
                    } else {
                        Image(systemName: "arrow.forward.to.line")
                    }
                    Text(isBusy ? HarborLocalization.text("Signing in") : HarborLocalization.text("Sign In"))
                        .harborFont(.headline)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(HarborPrimaryButtonStyle())
            .opacity(canSubmit ? 1 : 0.45)
            .disabled(!canSubmit)
            .padding(.top, 4)
        }
        .padding(16)
        .background(Theme.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.border, lineWidth: 1))
    }

    private var footnote: some View {
        Text(HarborLocalization.text("Your credentials are sent directly to Stremio's API over HTTPS. Your session key is stored in the iOS Keychain."))
            .font(.caption2)
            .foregroundColor(Theme.textSecondary.opacity(0.7))
            .multilineTextAlignment(.center)
            .padding(.bottom, 24)
    }

    private func submit() {
        guard canSubmit else { return }
        isBusy = true
        errorMessage = nil
        Task {
            defer { isBusy = false }
            do {
                try await auth.signIn(
                    email: email.trimmingCharacters(in: .whitespaces),
                    password: password
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
