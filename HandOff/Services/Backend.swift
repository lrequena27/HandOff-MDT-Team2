import Foundation

/// Where the user is in sign-in. Two-factor is mandatory: nobody reaches
/// `.signedIn` without passing an authenticator-app code.
enum AuthStep: Equatable {
    case signedOut
    case needsMFAEnroll               // password OK, no authenticator set up yet
    case needsMFAVerify(factorId: String)
    case signedIn(Profile)
    case awaitingEmailConfirmation(String)
}

struct TOTPSetup: Equatable {
    let factorId: String
    let secret: String
    let uri: String                   // otpauth://… — rendered as a QR code on screen
}

struct BackendError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Everything the app needs from a server. Two implementations:
/// `SupabaseBackend` (real database) and `DemoBackend` (sample data, no setup).
@MainActor
protocol Backend: AnyObject {
    var isDemo: Bool { get }

    // Auth
    func restoreSession() async -> AuthStep
    func signIn(email: String, password: String) async throws -> AuthStep
    func signUp(email: String, password: String, fullName: String, role: Role) async throws -> AuthStep
    func startTOTPEnrollment() async throws -> TOTPSetup
    func verifyMFA(factorId: String, code: String) async throws -> Profile
    func signOut() async
    func updateProfile(_ profile: Profile) async throws

    // Hand-offs
    func handoffs() async throws -> [Handoff]
    func saveHandoff(_ handoff: Handoff) async throws
    func deleteHandoff(_ id: UUID) async throws
    func createExampleHandoff() async throws -> UUID
    func assignSubstitute(handoff: UUID, email: String) async throws -> (id: UUID?, name: String)

    // Lessons
    func lessons(for handoff: UUID) async throws -> [Lesson]
    func saveLesson(_ lesson: Lesson) async throws
    func deleteLesson(_ id: UUID) async throws
    func setLessonStatus(_ lesson: UUID, status: LessonStatus, note: String) async throws
    func notes(for lesson: UUID) async throws -> [LessonNote]
    func addNote(to lesson: UUID, body: String) async throws

    // Reports
    func reports() async throws -> [Report]
    func saveReport(_ report: Report) async throws

    // Files
    func materials(for handoff: UUID) async throws -> [Material]
    func uploadMaterial(handoff: UUID, title: String, kind: MaterialKind, fileURL: URL) async throws
    func deleteMaterial(_ material: Material) async throws
    func fileURL(for material: Material) async throws -> URL
}
