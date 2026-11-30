import SwiftUI
import UIKit

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var fullName = ""
    @State private var role: Role = .substitute
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focus: Field?

    enum Mode { case signIn, signUp }
    enum Field { case name, email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                if case .awaitingEmailConfirmation(let address) = model.step {
                    Card {
                        Label("Check \(address) for a confirmation link, then sign in here.", systemImage: "envelope.badge")
                            .font(.subheadline.weight(.semibold))
                    }
                }

                VStack(spacing: 12) {
                    if mode == .signUp {
                        field("Full name", text: $fullName, icon: "person")
                            .textContentType(.name).focused($focus, equals: .name)
                        Picker("I am a", selection: $role) {
                            ForEach(Role.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    field("School email", text: $email, icon: "envelope")
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focus, equals: .email)
                    secureField
                    ErrorText(message: error)
                }

                Button(action: submit) {
                    if busy { ProgressView().tint(.white) } else { Text(mode == .signIn ? "Continue" : "Create account") }
                }
                .buttonStyle(.primary)
                .disabled(busy)

                Button(mode == .signIn ? "New here? Create an account" : "Have an account? Sign in") {
                    withAnimation { mode = mode == .signIn ? .signUp : .signIn; error = nil }
                }
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)

                if model.backend.isDemo && mode == .signIn { demoAccounts }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.paper.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Color.apple, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("Hand Off").font(.largeTitle.weight(.black)).foregroundStyle(Color.ink).padding(.top, 12)
            Text("Everything your substitute needs, in one place.")
                .font(.body.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(.top, 32)
    }

    private func field(_ title: String, text: Binding<String>, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
            TextField(title, text: text).submitLabel(.next).onSubmit(advance)
        }
        .padding(.horizontal, 16).frame(height: 54)
        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.line))
    }

    private var secureField: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock").foregroundStyle(.secondary).frame(width: 20)
            SecureField("Password", text: $password)
                .textContentType(mode == .signIn ? UITextContentType.password : UITextContentType.newPassword)
                .submitLabel(.go).onSubmit(submit)
                .focused($focus, equals: .password)
        }
        .padding(.horizontal, 16).frame(height: 54)
        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.line))
    }

    private var demoAccounts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DEMO MODE · TAP TO FILL").font(.caption.weight(.heavy)).foregroundStyle(Color.brown)
            HStack {
                ForEach(DemoBackend.accounts, id: \.email) { account in
                    Button {
                        email = account.email; password = account.password; error = nil
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.label).font(.subheadline.weight(.bold))
                            Text(account.email).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.creamSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func advance() {
        switch focus {
        case .name: focus = .email
        case .email: focus = .password
        default: submit()
        }
    }

    private func submit() {
        error = nil
        guard !email.trimmed.isEmpty, !password.isEmpty else { error = "Enter your email and password."; return }
        if mode == .signUp {
            guard !fullName.trimmed.isEmpty else { error = "Enter your name."; return }
            guard password.count >= 8 else { error = "Use at least 8 characters for your password."; return }
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let next: AuthStep
                if mode == .signIn {
                    next = try await model.backend.signIn(email: email, password: password)
                } else {
                    next = try await model.backend.signUp(email: email, password: password, fullName: fullName, role: role)
                }
                password = ""
                model.step = next
            } catch {
                self.error = error.localizedDescription
                password = ""
            }
        }
    }
}
