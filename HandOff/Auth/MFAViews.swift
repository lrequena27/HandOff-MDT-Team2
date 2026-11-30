import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

// MARK: - Six-digit code entry

/// One hidden text field drives six boxes, so paste and iOS "From Messages/Passwords" autofill both work.
struct CodeField: View {
    @Binding var code: String
    var onComplete: (String) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .opacity(0.02)
                .onChange(of: code) { _, new in
                    let digits = String(new.filter(\.isNumber).prefix(6))
                    if digits != new { code = digits }
                    if digits.count == 6 { onComplete(digits) }
                }
            HStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { i in
                    let chars = Array(code)
                    Text(i < chars.count ? String(chars[i]) : "")
                        .font(.title.weight(.heavy).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(focused && i == min(chars.count, 5) ? Color.brown : Color.line, lineWidth: 2)
                        )
                }
            }
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear { focused = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Six-digit code")
        .accessibilityValue(code)
    }
}

// MARK: - Verify (returning user)

struct MFAVerifyView: View {
    @Environment(AppModel.self) private var model
    let factorId: String
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false
    @State private var attempts = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            BackToSignIn()
            ShieldHeader(title: "Verify it's you",
                         subtitle: "Open your authenticator app and enter the 6-digit code for Hand Off.")
            CodeField(code: $code) { verify($0) }
            ErrorText(message: error)
            Button { verify(code) } label: {
                if busy { ProgressView().tint(.white) } else { Text("Verify") }
            }
            .buttonStyle(.primary).disabled(busy || code.count < 6)
            if model.backend.isDemo { DemoCodeHint() }
            Spacer()
        }
        .padding(24)
        .background(Color.paper.ignoresSafeArea())
    }

    private func verify(_ value: String) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let profile = try await model.backend.verifyMFA(factorId: factorId, code: value)
                model.step = .signedIn(profile)
            } catch {
                attempts += 1
                code = ""
                if attempts >= 5 {
                    await model.signOut()
                } else {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Enroll (first sign-in)

struct MFAEnrollView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var setup: TOTPSetup?
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                BackToSignIn()
                ShieldHeader(title: "Protect your account",
                             subtitle: "Hand Off holds student information, so every account uses two-step sign-in. It takes a minute.")

                if let setup {
                    step(1, "Add Hand Off to an authenticator app") {
                        VStack(spacing: 14) {
                            if let qr = QRCode.image(for: setup.uri) {
                                Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                                    .frame(width: 180, height: 180)
                                    .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 16))
                                    .accessibilityLabel("QR code for your authenticator app")
                            }
                            Text("Scan with Apple Passwords, Google Authenticator, 1Password or similar.")
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            HStack {
                                Button("Open authenticator") {
                                    if let url = URL(string: setup.uri) { openURL(url) }
                                }
                                Spacer()
                                Button(copied ? "Copied" : "Copy setup key") {
                                    UIPasteboard.general.string = setup.secret
                                    copied = true
                                }
                            }
                            .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                    }

                    step(2, "Enter the 6-digit code it shows") {
                        VStack(spacing: 12) {
                            CodeField(code: $code) { verify($0, factorId: setup.factorId) }
                            ErrorText(message: error)
                        }
                    }

                    Button { verify(code, factorId: setup.factorId) } label: {
                        if busy { ProgressView().tint(.white) } else { Text("Turn on two-step sign-in") }
                    }
                    .buttonStyle(.primary).disabled(busy || code.count < 6)

                    if model.backend.isDemo { DemoCodeHint() }
                } else if let error {
                    ErrorText(message: error)
                    Button("Try again") { Task { await start() } }.buttonStyle(.primary)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(24)
        }
        .background(Color.paper.ignoresSafeArea())
        .task { await start() }
    }

    private func step<C: View>(_ n: Int, _ title: String, @ViewBuilder content: () -> C) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text("\(n)").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Color.brown, in: Circle())
                    Text(title).font(.headline)
                }
                content()
            }
        }
    }

    private func start() async {
        error = nil
        do { setup = try await model.backend.startTOTPEnrollment() }
        catch { self.error = error.localizedDescription }
    }

    private func verify(_ value: String, factorId: String) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let profile = try await model.backend.verifyMFA(factorId: factorId, code: value)
                model.step = .signedIn(profile)
            } catch {
                self.error = error.localizedDescription
                code = ""
            }
        }
    }
}

// MARK: - Shared bits

private struct ShieldHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 34)).foregroundStyle(Color.olive)
                .frame(width: 68, height: 68).background(Color.cream, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(title).font(.largeTitle.weight(.black)).padding(.top, 8)
            Text(subtitle).font(.body.weight(.medium)).foregroundStyle(.secondary)
        }
    }
}

private struct BackToSignIn: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { Task { await model.signOut() } } label: {
            Label("Back", systemImage: "chevron.left").font(.body.weight(.semibold))
        }
    }
}

private struct DemoCodeHint: View {
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                Text("DEMO MODE").font(.caption.weight(.heavy)).foregroundStyle(Color.brown)
                Text("Use a real authenticator code, or the shortcut **123456**.").font(.subheadline)
            }
        }
    }
}

enum QRCode {
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
