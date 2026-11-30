import SwiftUI
import LocalAuthentication

/// App-wide state: which backend we're on, and where the user is in sign-in.
@MainActor
@Observable
final class AppModel {
    let backend: Backend
    var step: AuthStep = .signedOut
    var isRestoring = true
    /// Locked behind Face ID after the app has been in the background (optional, set in Account).
    var isLocked = false
    private var backgroundedAt: Date?

    static let faceIDKey = "requireFaceID"

    init(backend: Backend) { self.backend = backend }

    var profile: Profile? {
        if case let .signedIn(p) = step { return p }
        return nil
    }

    func restore() async {
        step = await backend.restoreSession()
        isRestoring = false
    }

    func signOut() async {
        await backend.signOut()
        step = .signedOut
        isLocked = false
    }

    func updateProfile(_ p: Profile) async throws {
        try await backend.updateProfile(p)
        step = .signedIn(p)
    }

    // MARK: Face ID app lock

    func scenePhaseChanged(_ phase: ScenePhase) {
        guard profile != nil, UserDefaults.standard.bool(forKey: Self.faceIDKey) else { return }
        switch phase {
        case .background:
            backgroundedAt = .now
        case .active:
            // Re-lock after 60 seconds away.
            if let t = backgroundedAt, Date().timeIntervalSince(t) > 60 { isLocked = true }
            backgroundedAt = nil
        default: break
        }
    }

    func unlock() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode or biometrics on this device: fall back to signing in again.
            await signOut()
            return
        }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Hand Off")) == true {
            isLocked = false
        }
    }

    static var biometryName: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }
}
