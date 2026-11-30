import Foundation
import Supabase

/// Talks to your Supabase project (Postgres + Auth + Storage).
/// The database itself enforces who can see what; see supabase/schema.sql.
@MainActor
final class SupabaseBackend: Backend {
    let isDemo = false
    private let client: SupabaseClient
    private let bucket = "materials"

    init(url: URL, anonKey: String) {
        client = SupabaseClient(supabaseURL: url, supabaseKey: anonKey)
    }

    // MARK: Auth

    func restoreSession() async -> AuthStep {
        guard (try? await client.auth.session) != nil else { return .signedOut }
        return (try? await nextStep()) ?? .signedOut
    }

    func signIn(email: String, password: String) async throws -> AuthStep {
        do {
            try await client.auth.signIn(email: email.trimmed.lowercased(), password: password)
        } catch {
            if String(describing: error).localizedCaseInsensitiveContains("not confirmed") {
                throw BackendError("Confirm your email first: open the link we sent you, then sign in here.")
            }
            throw BackendError("That email or password is incorrect.")
        }
        return try await nextStep()
    }

    func signUp(email: String, password: String, fullName: String, role: Role) async throws -> AuthStep {
        let response = try await client.auth.signUp(
            email: email.trimmed.lowercased(),
            password: password,
            data: ["full_name": .string(fullName.trimmed), "role": .string(role.rawValue)]
        )
        // If "Confirm email" is on in Supabase, there is no session until the link is tapped.
        guard response.session != nil else { return .awaitingEmailConfirmation(email) }
        return try await nextStep()
    }

    /// Decides whether the user must set up, or enter, their second factor.
    private func nextStep() async throws -> AuthStep {
        let aal = try await client.auth.mfa.getAuthenticatorAssuranceLevel()
        if aal.currentLevel == "aal2" { return .signedIn(try await loadProfile()) }
        let factors = try await client.auth.mfa.listFactors()
        if let factor = factors.totp.first { return .needsMFAVerify(factorId: factor.id) }
        return .needsMFAEnroll
    }

    func startTOTPEnrollment() async throws -> TOTPSetup {
        // Clear any half-finished setup from an earlier attempt.
        let existing = try await client.auth.mfa.listFactors()
        for factor in existing.all where factor.status == .unverified {
            _ = try? await client.auth.mfa.unenroll(params: MFAUnenrollParams(factorId: factor.id))
        }
        let enrolled = try await client.auth.mfa.enroll(
            params: MFATotpEnrollParams(issuer: "Hand Off", friendlyName: "Authenticator \(Int(Date().timeIntervalSince1970))")
        )
        guard let totp = enrolled.totp else { throw BackendError("Could not start authenticator setup.") }
        return TOTPSetup(factorId: enrolled.id, secret: totp.secret, uri: totp.uri)
    }

    func verifyMFA(factorId: String, code: String) async throws -> Profile {
        do {
            try await client.auth.mfa.challengeAndVerify(params: MFAChallengeAndVerifyParams(factorId: factorId, code: code))
        } catch {
            throw BackendError("That code didn't work. Codes change every 30 seconds — try the newest one.")
        }
        return try await loadProfile()
    }

    func signOut() async {
        try? await client.auth.signOut()
    }

    private func uid() async throws -> UUID { try await client.auth.session.user.id }

    private func loadProfile() async throws -> Profile {
        try await client.from("profiles").select().eq("id", value: uid()).single().execute().value
    }

    func updateProfile(_ profile: Profile) async throws {
        struct Patch: Encodable { let full_name: String; let school: String; let classroom: String }
        try await client.from("profiles")
            .update(Patch(full_name: profile.fullName, school: profile.school, classroom: profile.classroom))
            .eq("id", value: profile.id)
            .execute()
    }

    // MARK: Hand-offs

    func handoffs() async throws -> [Handoff] {
        try await client.from("handoffs").select().order("day").execute().value
    }

    func saveHandoff(_ handoff: Handoff) async throws {
        try await client.from("handoffs").upsert(handoff).execute()
    }

    func deleteHandoff(_ id: UUID) async throws {
        try await client.from("handoffs").delete().eq("id", value: id).execute()
    }

    func createExampleHandoff() async throws -> UUID {
        try await client.rpc("seed_example_handoff").execute().value
    }

    func assignSubstitute(handoff: UUID, email: String) async throws -> (id: UUID?, name: String) {
        struct Params: Encodable { let h: UUID; let sub_email: String }
        do {
            let name: String = try await client.rpc("assign_substitute", params: Params(h: handoff, sub_email: email))
                .execute().value
            return (nil, name)   // the server stored the id; we reload the hand-off afterwards
        } catch {
            throw BackendError("No substitute account uses that email yet. Ask them to sign up in Hand Off first.")
        }
    }

    // MARK: Lessons

    func lessons(for handoff: UUID) async throws -> [Lesson] {
        try await client.from("lessons").select().eq("handoff_id", value: handoff).order("position").execute().value
    }

    func saveLesson(_ lesson: Lesson) async throws {
        try await client.from("lessons").upsert(lesson).execute()
    }

    func deleteLesson(_ id: UUID) async throws {
        try await client.from("lessons").delete().eq("id", value: id).execute()
    }

    func setLessonStatus(_ lesson: UUID, status: LessonStatus, note: String) async throws {
        struct Params: Encodable { let lesson: UUID; let new_status: String; let note: String }
        try await client.rpc("set_lesson_status", params: Params(lesson: lesson, new_status: status.rawValue, note: note))
            .execute()
    }

    func notes(for lesson: UUID) async throws -> [LessonNote] {
        try await client.from("lesson_notes").select().eq("lesson_id", value: lesson).order("created_at").execute().value
    }

    func addNote(to lesson: UUID, body: String) async throws {
        struct New: Encodable { let lesson_id: UUID; let body: String }
        try await client.from("lesson_notes").insert(New(lesson_id: lesson, body: body)).execute()
    }

    // MARK: Reports

    func reports() async throws -> [Report] {
        // Row Level Security returns a substitute's own reports, or a teacher's submitted ones.
        try await client.from("reports").select().order("updated_at", ascending: false).execute().value
    }

    func saveReport(_ report: Report) async throws {
        try await client.from("reports").upsert(report, onConflict: "handoff_id").execute()
    }

    // MARK: Files

    func materials(for handoff: UUID) async throws -> [Material] {
        try await client.from("materials").select().eq("handoff_id", value: handoff).order("created_at").execute().value
    }

    func uploadMaterial(handoff: UUID, title: String, kind: MaterialKind, fileURL: URL) async throws {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: fileURL)
        guard data.count <= 10 * 1024 * 1024 else { throw BackendError("Files must be 10 MB or smaller.") }

        let filename = fileURL.lastPathComponent
        let mime = MimeType.of(fileURL)
        let path = "\(handoff.uuidString.lowercased())/\(UUID().uuidString.lowercased())-\(filename)"
        try await client.storage.from(bucket).upload(path, data: data, options: FileOptions(contentType: mime))

        let row = Material(id: UUID(), handoffId: handoff, title: title, kind: kind, storagePath: path,
                           filename: filename, mimeType: mime, sizeBytes: data.count)
        try await client.from("materials").insert(row).execute()
    }

    func deleteMaterial(_ material: Material) async throws {
        _ = try await client.storage.from(bucket).remove(paths: [material.storagePath])
        try await client.from("materials").delete().eq("id", value: material.id).execute()
    }

    func fileURL(for material: Material) async throws -> URL {
        // Short-lived link; files are never public.
        try await client.storage.from(bucket).createSignedURL(path: material.storagePath, expiresIn: 600)
    }
}

enum MimeType {
    static func of(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "pdf": "application/pdf"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "heic": "image/heic"
        case "doc": "application/msword"
        case "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "xls": "application/vnd.ms-excel"
        case "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        case "txt": "text/plain"
        default: "application/octet-stream"
        }
    }
}
