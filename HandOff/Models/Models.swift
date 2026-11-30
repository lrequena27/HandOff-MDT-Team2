import Foundation

// MARK: - People

enum Role: String, Codable, CaseIterable, Identifiable {
    case teacher, substitute
    var id: String { rawValue }
    var label: String { self == .teacher ? "Classroom teacher" : "Substitute teacher" }
}

struct Profile: Codable, Identifiable, Equatable {
    var id: UUID
    var email: String
    var fullName: String
    var role: Role
    var school: String
    var classroom: String

    var firstName: String { fullName.split(separator: " ").first.map(String.init) ?? fullName }
    var initials: String {
        fullName.split(separator: " ").prefix(2).compactMap(\.first).map { String($0) }.joined().uppercased()
    }

    enum CodingKeys: String, CodingKey {
        case id, email, role, school, classroom
        case fullName = "full_name"
    }
}

// MARK: - Hand-off (one substitute day)

struct InfoSection: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var title: String
    var icon: String            // room | rules | needs | notes | other
    var items: [String]
    var confidential: Bool

    var symbol: String {
        switch icon {
        case "room": "door.left.hand.open"
        case "rules": "list.bullet.clipboard"
        case "needs": "heart.text.square"
        case "notes": "text.bubble"
        default: "square.text.square"
        }
    }
}

struct Contact: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var name: String
    var role: String
    var phone: String
}

struct Procedure: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var title: String
    var body: String
}

enum HandoffStatus: String, Codable { case draft, shared }

struct Handoff: Codable, Identifiable, Equatable, Hashable {
    var id: UUID
    var teacherId: UUID
    var teacherName: String
    var substituteId: UUID?
    var substituteName: String?
    var status: HandoffStatus
    var school: String
    var address: String
    var room: String
    var grade: String
    var subject: String
    var day: String             // yyyy-MM-dd
    var startTime: String       // HH:mm
    var endTime: String
    var studentCount: Int
    var sections: [InfoSection]
    var contacts: [Contact]
    var procedures: [Procedure]

    enum CodingKeys: String, CodingKey {
        case id, status, school, address, room, grade, subject, day, sections, contacts, procedures
        case teacherId = "teacher_id", teacherName = "teacher_name"
        case substituteId = "substitute_id", substituteName = "substitute_name"
        case startTime = "start_time", endTime = "end_time", studentCount = "student_count"
    }

    var date: Date { DateFormatter.isoDay.date(from: day) ?? .now }
    var isToday: Bool { Calendar.current.isDateInToday(date) }
    var isPast: Bool { !isToday && date < Calendar.current.startOfDay(for: .now) }
    var title: String { [grade, subject].filter { !$0.isEmpty }.joined(separator: " ") }
    var dayLabel: String { date.formatted(.dateTime.weekday(.wide).month(.wide).day()) }
    var shortDay: String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    var hours: String { "\(Clock.display(startTime)) – \(Clock.display(endTime))" }

    static func blank(teacher: Profile) -> Handoff {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        return Handoff(
            id: UUID(), teacherId: teacher.id, teacherName: teacher.fullName,
            substituteId: nil, substituteName: nil, status: .draft,
            school: teacher.school, address: "", room: teacher.classroom, grade: "", subject: "",
            day: DateFormatter.isoDay.string(from: tomorrow), startTime: "08:00", endTime: "15:00",
            studentCount: 0,
            sections: [
                InfoSection(id: "room", title: "Classroom & Location", icon: "room", items: [], confidential: false),
                InfoSection(id: "rules", title: "Rules & Routines", icon: "rules", items: [], confidential: false),
                InfoSection(id: "needs", title: "Student Needs", icon: "needs", items: [], confidential: true),
                InfoSection(id: "notes", title: "Notes from me", icon: "notes", items: [], confidential: false),
            ],
            contacts: [], procedures: []
        )
    }
}

// MARK: - Lessons

enum LessonStatus: String, Codable, CaseIterable, Identifiable {
    case notStarted = "Not Started"
    case inProgress = "In Progress"
    case completed = "Completed"
    case partial = "Partially Completed"
    var id: String { rawValue }
    var short: String {
        switch self {
        case .notStarted: "Not started"
        case .inProgress: "In progress"
        case .completed: "Done"
        case .partial: "Partly done"
        }
    }
    var symbol: String {
        switch self {
        case .notStarted: "circle"
        case .inProgress: "circle.lefthalf.filled"
        case .completed: "checkmark.circle.fill"
        case .partial: "circle.bottomhalf.filled"
        }
    }
}

struct Lesson: Codable, Identifiable, Equatable, Hashable {
    var id: UUID
    var handoffId: UUID
    var position: Int
    var startTime: String
    var endTime: String
    var title: String
    var subject: String
    var kind: String
    var objective: String
    var materials: [String]
    var instructions: [String]
    var earlyFinishers: String
    var status: LessonStatus
    var statusNote: String

    enum CodingKeys: String, CodingKey {
        case id, position, title, subject, kind, objective, materials, instructions, status
        case handoffId = "handoff_id", startTime = "start_time", endTime = "end_time"
        case earlyFinishers = "early_finishers", statusNote = "status_note"
    }

    var hours: String { "\(Clock.display(startTime)) – \(Clock.display(endTime))" }
    var isBreak: Bool { kind == "Routine" && (subject == "Break" || title.localizedCaseInsensitiveContains("lunch") || title.localizedCaseInsensitiveContains("recess")) }

    static let kinds = ["New Material", "Review", "Independent Practice", "Routine"]

    static func blank(handoff: UUID, position: Int, after previous: Lesson?) -> Lesson {
        let start = previous?.endTime ?? "08:00"
        return Lesson(id: UUID(), handoffId: handoff, position: position, startTime: start,
                      endTime: Clock.adding(minutes: 45, to: start), title: "", subject: "", kind: "New Material",
                      objective: "", materials: [], instructions: [], earlyFinishers: "",
                      status: .notStarted, statusNote: "")
    }
}

struct LessonNote: Codable, Identifiable, Equatable, Hashable {
    var id: UUID
    var lessonId: UUID
    var authorId: UUID
    var body: String
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body
        case lessonId = "lesson_id", authorId = "author_id", createdAt = "created_at"
    }
}

// MARK: - End-of-day report

struct Report: Codable, Identifiable, Equatable, Hashable {
    var id: UUID
    var handoffId: UUID
    var substituteId: UUID
    var status: HandoffReportStatus
    var understanding: String
    var struggled: [String]
    var reviewNote: String
    var behavior: String
    var incident: Bool
    var incidentType: String
    var incidentDetail: String
    var behaviorComments: String
    var additionalNotes: String
    var submittedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, status, understanding, struggled, behavior, incident
        case handoffId = "handoff_id", substituteId = "substitute_id"
        case reviewNote = "review_note", incidentType = "incident_type", incidentDetail = "incident_detail"
        case behaviorComments = "behavior_comments", additionalNotes = "additional_notes", submittedAt = "submitted_at"
    }

    static func blank(handoff: UUID, substitute: UUID) -> Report {
        Report(id: UUID(), handoffId: handoff, substituteId: substitute, status: .draft, understanding: "",
               struggled: [], reviewNote: "", behavior: "", incident: false, incidentType: "", incidentDetail: "",
               behaviorComments: "", additionalNotes: "", submittedAt: nil)
    }

    static let understandingOptions = ["All of it", "Most of it", "Some of it", "Not yet"]
    static let behaviorOptions = ["Excellent", "Good", "Mixed", "Challenging"]
    static let incidentTypes = ["Student conflict", "Disrespectful behavior", "Tardiness / leaving the room",
                                "Minor injury or illness", "Technology misuse", "Other"]
}

enum HandoffReportStatus: String, Codable { case draft, submitted }

// MARK: - Files

enum MaterialKind: String, Codable, CaseIterable, Identifiable {
    case lessonPlan = "lesson-plan", schedule, worksheet, seatingChart = "seating-chart", other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .lessonPlan: "Lesson plan"
        case .schedule: "Schedule"
        case .worksheet: "Worksheet"
        case .seatingChart: "Seating chart"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .lessonPlan: "doc.text"
        case .schedule: "calendar"
        case .worksheet: "pencil.and.list.clipboard"
        case .seatingChart: "square.grid.3x3"
        case .other: "paperclip"
        }
    }
}

struct Material: Codable, Identifiable, Equatable, Hashable {
    var id: UUID
    var handoffId: UUID
    var title: String
    var kind: MaterialKind
    var storagePath: String
    var filename: String
    var mimeType: String
    var sizeBytes: Int

    enum CodingKeys: String, CodingKey {
        case id, title, kind, filename
        case handoffId = "handoff_id", storagePath = "storage_path", mimeType = "mime_type", sizeBytes = "size_bytes"
    }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file) }
}

// MARK: - "Nothing missing" checklist

/// The core promise of the app: before a teacher can share a plan, every
/// piece a substitute needs is present. Required items block sharing.
struct ReadinessItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let done: Bool
    let required: Bool
}

extension Handoff {
    func readiness(lessons: [Lesson], materials: [Material]) -> [ReadinessItem] {
        func filled(_ id: String) -> Bool { sections.first { $0.id == id }?.items.contains { !$0.trimmed.isEmpty } ?? false }
        let lessonsOK = !lessons.isEmpty && lessons.allSatisfy { !$0.title.trimmed.isEmpty }
        let instructionsOK = lessons.filter { !$0.isBreak }.allSatisfy { !$0.instructions.isEmpty }
        return [
            ReadinessItem(id: "basics", title: "Day, room & times", detail: "School, room, date and hours",
                          done: !school.trimmed.isEmpty && !room.trimmed.isEmpty, required: true),
            ReadinessItem(id: "lessons", title: "Schedule", detail: lessons.isEmpty ? "Add each block of the day" : "\(lessons.count) blocks",
                          done: lessonsOK, required: true),
            ReadinessItem(id: "instructions", title: "Step-by-step instructions", detail: "Every lesson says what to do",
                          done: lessonsOK && instructionsOK, required: true),
            ReadinessItem(id: "room", title: "Classroom & location", detail: "Where things are, seating chart",
                          done: filled("room"), required: true),
            ReadinessItem(id: "rules", title: "Rules & routines", detail: "Expectations, transitions",
                          done: filled("rules"), required: false),
            ReadinessItem(id: "needs", title: "Student needs", detail: "Allergies, accommodations (kept private)",
                          done: filled("needs"), required: true),
            ReadinessItem(id: "procedures", title: "Emergency procedures", detail: "Fire, lockdown, medical",
                          done: procedures.count >= 1, required: true),
            ReadinessItem(id: "contacts", title: "Who to call", detail: "Office and a nearby teacher",
                          done: contacts.count >= 2, required: true),
            ReadinessItem(id: "files", title: "Files", detail: "Worksheets, seating chart (optional)",
                          done: !materials.isEmpty, required: false),
            ReadinessItem(id: "sub", title: "Substitute", detail: substituteName ?? "Who's covering",
                          done: substituteId != nil, required: true),
        ]
    }
}

// MARK: - Helpers

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension DateFormatter {
    static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// Times are stored as "HH:mm" (24-hour) strings so they round-trip cleanly with Postgres.
enum Clock {
    static func minutes(_ hhmm: String) -> Int {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        guard p.count >= 2 else { return 0 }
        return p[0] * 60 + p[1]
    }
    static func string(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
    static func adding(minutes: Int, to hhmm: String) -> String { string(self.minutes(hhmm) + minutes) }
    static func display(_ hhmm: String) -> String {
        let m = minutes(hhmm)
        let h = m / 60, mm = m % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        return mm == 0 ? "\(h12) \(h < 12 ? "AM" : "PM")" : String(format: "%d:%02d %@", h12, mm, h < 12 ? "AM" : "PM")
    }
    static func date(_ hhmm: String) -> Date {
        let m = minutes(hhmm)
        return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
    }
    static func hhmm(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return string((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }
    static var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: .now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
