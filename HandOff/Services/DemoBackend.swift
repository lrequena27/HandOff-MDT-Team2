import Foundation
import CryptoKit

/// Runs the whole app on sample data, with no server. Used automatically when
/// Config.swift has no Supabase URL, so you can try everything in the simulator.
///
/// Two-factor works for real here too: scan the QR code with any authenticator
/// app (Apple Passwords, Google Authenticator, 1Password…) and use its code.
/// The shortcut code 123456 also works in demo mode only.
@MainActor
final class DemoBackend: Backend {
    let isDemo = true

    static let demoSecret = "HANDOFFDEMOSECRETKEY234567ABCDEF"   // base32 (160-bit), shared by both demo accounts
    struct DemoAccount: Hashable { let email: String; let password: String; let label: String }
    static let accounts = [
        DemoAccount(email: "alex.johnson@school.edu", password: "Handoff2025", label: "Substitute"),
        DemoAccount(email: "victoria.chen@school.edu", password: "Classroom2025", label: "Teacher"),
    ]

    private var profiles: [Profile] = SampleData.profiles
    private var passwords: [String: String] = [
        "alex.johnson@school.edu": "Handoff2025",
        "victoria.chen@school.edu": "Classroom2025",
    ]
    /// The substitute already has an authenticator; the teacher sets one up on first sign-in.
    private var enrolled: Set<String> = ["alex.johnson@school.edu"]
    private var pending: Profile?
    private var current: Profile?

    private var allHandoffs = SampleData.handoffs
    private var allLessons = SampleData.lessons
    private var allNotes = SampleData.notes
    private var allReports = SampleData.reports
    private var allMaterials: [Material] = SampleData.materials
    private var files: [UUID: URL] = [:]

    private func pause() async { try? await Task.sleep(for: .milliseconds(250)) }

    // MARK: Auth

    func restoreSession() async -> AuthStep { .signedOut }

    func signIn(email: String, password: String) async throws -> AuthStep {
        await pause()
        let e = email.trimmed.lowercased()
        guard passwords[e] == password, let p = profiles.first(where: { $0.email == e }) else {
            throw BackendError("That email or password is incorrect.")
        }
        pending = p
        return enrolled.contains(e) ? .needsMFAVerify(factorId: "demo") : .needsMFAEnroll
    }

    func signUp(email: String, password: String, fullName: String, role: Role) async throws -> AuthStep {
        await pause()
        let e = email.trimmed.lowercased()
        guard passwords[e] == nil else { throw BackendError("An account with that email already exists.") }
        let p = Profile(id: UUID(), email: e, fullName: fullName.trimmed, role: role, school: "", classroom: "")
        profiles.append(p)
        passwords[e] = password
        pending = p
        return .needsMFAEnroll
    }

    func startTOTPEnrollment() async throws -> TOTPSetup {
        let account = pending?.email ?? "demo"
        return TOTPSetup(factorId: "demo", secret: Self.demoSecret,
                         uri: "otpauth://totp/Hand%20Off:\(account)?secret=\(Self.demoSecret)&issuer=Hand%20Off")
    }

    func verifyMFA(factorId: String, code: String) async throws -> Profile {
        await pause()
        guard let p = pending else { throw BackendError("Your sign-in expired. Start again.") }
        let ok = code == "123456" || TOTP.isValid(code: code, base32Secret: Self.demoSecret)
        guard ok else { throw BackendError("That code didn't work. Codes change every 30 seconds — try the newest one.") }
        enrolled.insert(p.email)
        current = p
        pending = nil
        return p
    }

    func signOut() async { current = nil; pending = nil }

    func updateProfile(_ profile: Profile) async throws {
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) { profiles[i] = profile }
        current = profile
    }

    private func me() throws -> Profile {
        guard let current else { throw BackendError("Please sign in again.") }
        return current
    }

    // MARK: Hand-offs (filtered the same way the real database does)

    private func visible(_ h: Handoff, to p: Profile) -> Bool {
        p.role == .teacher ? h.teacherId == p.id : (h.substituteId == p.id && h.status == .shared)
    }

    func handoffs() async throws -> [Handoff] {
        let p = try me()
        return allHandoffs.filter { visible($0, to: p) }.sorted { $0.day < $1.day }
    }

    func saveHandoff(_ handoff: Handoff) async throws {
        if let i = allHandoffs.firstIndex(where: { $0.id == handoff.id }) { allHandoffs[i] = handoff }
        else { allHandoffs.append(handoff) }
    }

    func deleteHandoff(_ id: UUID) async throws {
        allHandoffs.removeAll { $0.id == id }
        allLessons.removeAll { $0.handoffId == id }
    }

    func createExampleHandoff() async throws -> UUID {
        let p = try me()
        var h = SampleData.handoffs[0]
        h.id = UUID(); h.teacherId = p.id; h.teacherName = p.fullName
        h.substituteId = nil; h.substituteName = nil; h.status = .draft
        h.day = DateFormatter.isoDay.string(from: Calendar.current.date(byAdding: .day, value: 1, to: .now)!)
        allHandoffs.append(h)
        for var l in SampleData.lessons where l.handoffId == SampleData.todayId {
            l.id = UUID(); l.handoffId = h.id; l.status = .notStarted; l.statusNote = ""
            allLessons.append(l)
        }
        return h.id
    }

    func assignSubstitute(handoff: UUID, email: String) async throws -> (id: UUID?, name: String) {
        await pause()
        guard let sub = profiles.first(where: { $0.email == email.trimmed.lowercased() && $0.role == .substitute }) else {
            throw BackendError("No substitute account uses that email yet. Try alex.johnson@school.edu.")
        }
        if let i = allHandoffs.firstIndex(where: { $0.id == handoff }) {
            allHandoffs[i].substituteId = sub.id
            allHandoffs[i].substituteName = sub.fullName
        }
        return (sub.id, sub.fullName)
    }

    // MARK: Lessons

    func lessons(for handoff: UUID) async throws -> [Lesson] {
        allLessons.filter { $0.handoffId == handoff }.sorted { $0.position < $1.position }
    }

    func saveLesson(_ lesson: Lesson) async throws {
        if let i = allLessons.firstIndex(where: { $0.id == lesson.id }) { allLessons[i] = lesson }
        else { allLessons.append(lesson) }
    }

    func deleteLesson(_ id: UUID) async throws { allLessons.removeAll { $0.id == id } }

    func setLessonStatus(_ lesson: UUID, status: LessonStatus, note: String) async throws {
        guard let i = allLessons.firstIndex(where: { $0.id == lesson }) else { return }
        allLessons[i].status = status
        allLessons[i].statusNote = status == .partial ? note : ""
    }

    func notes(for lesson: UUID) async throws -> [LessonNote] {
        allNotes.filter { $0.lessonId == lesson }.sorted { $0.createdAt < $1.createdAt }
    }

    func addNote(to lesson: UUID, body: String) async throws {
        allNotes.append(LessonNote(id: UUID(), lessonId: lesson, authorId: try me().id, body: body, createdAt: .now))
    }

    // MARK: Reports

    func reports() async throws -> [Report] {
        let p = try me()
        if p.role == .substitute { return allReports.filter { $0.substituteId == p.id } }
        let mine = Set(allHandoffs.filter { $0.teacherId == p.id }.map(\.id))
        return allReports.filter { $0.status == .submitted && mine.contains($0.handoffId) }
    }

    func saveReport(_ report: Report) async throws {
        await pause()
        if let i = allReports.firstIndex(where: { $0.handoffId == report.handoffId }) {
            guard allReports[i].status == .draft else { throw BackendError("This report was already submitted.") }
            allReports[i] = report
        } else {
            allReports.append(report)
        }
    }

    // MARK: Files

    func materials(for handoff: UUID) async throws -> [Material] {
        allMaterials.filter { $0.handoffId == handoff }
    }

    func uploadMaterial(handoff: UUID, title: String, kind: MaterialKind, fileURL: URL) async throws {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: fileURL)
        guard data.count <= 10 * 1024 * 1024 else { throw BackendError("Files must be 10 MB or smaller.") }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(fileURL.lastPathComponent)")
        try data.write(to: copy)
        let m = Material(id: UUID(), handoffId: handoff, title: title, kind: kind, storagePath: copy.path,
                         filename: fileURL.lastPathComponent, mimeType: MimeType.of(fileURL), sizeBytes: data.count)
        files[m.id] = copy
        allMaterials.append(m)
    }

    func deleteMaterial(_ material: Material) async throws {
        allMaterials.removeAll { $0.id == material.id }
    }

    func fileURL(for material: Material) async throws -> URL {
        if let url = files[material.id] { return url }
        // Sample files: write a small placeholder so the preview has something to open.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(material.title).txt")
        try "\(material.title)\n\nThis is a sample file in demo mode. Upload a real file from the teacher account to see it here."
            .write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

/// RFC 6238 time-based one-time passwords (what authenticator apps generate).
enum TOTP {
    static func code(base32Secret: String, at date: Date = .now, digits: Int = 6, period: TimeInterval = 30) -> String? {
        guard let key = base32Decode(base32Secret) else { return nil }
        var counter = UInt64(date.timeIntervalSince1970 / period).bigEndian
        let message = withUnsafeBytes(of: &counter) { Data($0) }
        let mac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key)))
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let value = (UInt32(mac[offset] & 0x7f) << 24) | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8) | UInt32(mac[offset + 3])
        let mod = UInt32(pow(10, Double(digits)))
        return String(format: "%0\(digits)u", value % mod)
    }

    /// Accepts the current code and the ones just before/after, to allow for clock drift.
    static func isValid(code: String, base32Secret: String) -> Bool {
        [-30.0, 0, 30].contains { self.code(base32Secret: base32Secret, at: Date().addingTimeInterval($0)) == code }
    }

    private static func base32Decode(_ s: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, value = 0
        var out = Data()
        for ch in s.uppercased() where ch != "=" {
            guard let idx = alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | idx
            bits += 5
            if bits >= 8 {
                out.append(UInt8((value >> (bits - 8)) & 0xff))
                bits -= 8
            }
        }
        return out
    }
}
