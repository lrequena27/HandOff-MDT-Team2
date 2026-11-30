import Foundation

/// Sample classroom used by demo mode. Dates are relative to today so the
/// "Today" screen always has something live to show.
enum SampleData {
    static let alexId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    static let victoriaId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    static let todayId = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    static let draftId = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000002")!
    static let upcomingId = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000003")!
    static let pastId = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000004")!

    static let profiles = [
        Profile(id: alexId, email: "alex.johnson@school.edu", fullName: "Alex Johnson", role: .substitute,
                school: "Maplewood School District", classroom: ""),
        Profile(id: victoriaId, email: "victoria.chen@school.edu", fullName: "Victoria Chen", role: .teacher,
                school: "Oakwood Elementary School", classroom: "Room 204"),
    ]

    private static func day(_ offset: Int) -> String {
        DateFormatter.isoDay.string(from: Calendar.current.date(byAdding: .day, value: offset, to: .now)!)
    }

    static let oakwoodSections = [
        InfoSection(id: "room", title: "Classroom & Location", icon: "room", items: [
            "Room 204, second floor, B Wing. Take the stairs next to the library.",
            "Seating chart is in the red folder on the teacher desk.",
            "Restroom passes hang by the door. One student at a time.",
        ], confidential: false),
        InfoSection(id: "rules", title: "Rules & Routines", icon: "rules", items: [
            "Raise your hand before speaking.",
            "Transitions: ring the chime. Students freeze, face you, and wait.",
            "Three reminders, then a quiet talk in the hallway.",
            "Line up by table groups: Cherries, Pears, Plums, Peaches.",
        ], confidential: false),
        InfoSection(id: "needs", title: "Student Needs", icon: "needs", items: [
            "Maya R.: extra time on written work; please do not cold-call.",
            "Jordan T.: uses a visual schedule. Preview transitions two minutes early.",
            "Eli and Sofia: reading support 12:30–12:55 with Ms. Park, Room 108.",
            "One student has a peanut allergy. Epinephrine kit is at the main office.",
        ], confidential: true),
        InfoSection(id: "notes", title: "Notes from me", icon: "notes", items: [
            "Thanks for being here! The class loves the fraction pizza song.",
            "Mr. Reyes next door is happy to help. I won't be checking messages.",
        ], confidential: false),
    ]

    static let oakwoodContacts = [
        Contact(id: "office", name: "Main Office · Mrs. Park", role: "Open 7:30 AM – 4:30 PM", phone: "555-014-2200"),
        Contact(id: "reyes", name: "Marcus Reyes", role: "Next door, Room 206", phone: "555-014-2206"),
        Contact(id: "brooks", name: "Dr. Anita Brooks", role: "Principal", phone: "555-014-2201"),
        Contact(id: "nurse", name: "Nurse Kim Alvarez", role: "Health Office", phone: "555-014-2210"),
    ]

    static let oakwoodProcedures = [
        Procedure(id: "fire", title: "Fire drill / evacuation",
                  body: "Take the attendance clipboard. Exit by the B Wing east door to the blue line on the field. Count heads, then raise the green card."),
        Procedure(id: "lockdown", title: "Lockdown",
                  body: "Lock the door, lights off, students to the reading nook away from windows. Stay silent until an administrator gives the all clear."),
        Procedure(id: "medical", title: "Medical concern",
                  body: "Call the Health Office at ext. 2210, then the main office. Never send an ill student alone."),
    ]

    static let handoffs: [Handoff] = [
        Handoff(id: todayId, teacherId: victoriaId, teacherName: "Victoria Chen", substituteId: alexId,
                substituteName: "Alex Johnson", status: .shared, school: "Oakwood Elementary School",
                address: "1450 Oakwood Lane, Maplewood, OR 97205", room: "Room 204", grade: "5th Grade",
                subject: "Math", day: day(0), startTime: "08:00", endTime: "15:00", studentCount: 24,
                sections: oakwoodSections, contacts: oakwoodContacts, procedures: oakwoodProcedures),
        Handoff(id: draftId, teacherId: victoriaId, teacherName: "Victoria Chen", substituteId: nil,
                substituteName: nil, status: .draft, school: "Oakwood Elementary School",
                address: "1450 Oakwood Lane, Maplewood, OR 97205", room: "Room 204", grade: "5th Grade",
                subject: "Math", day: day(6), startTime: "08:00", endTime: "15:00", studentCount: 24,
                sections: [oakwoodSections[0], InfoSection(id: "rules", title: "Rules & Routines", icon: "rules", items: [], confidential: false),
                           InfoSection(id: "needs", title: "Student Needs", icon: "needs", items: [], confidential: true)],
                contacts: [oakwoodContacts[0]], procedures: []),
        Handoff(id: upcomingId, teacherId: UUID(), teacherName: "Priya Nair", substituteId: alexId,
                substituteName: "Alex Johnson", status: .shared, school: "Lincoln Park Elementary",
                address: "88 Birchwood Ave, Maplewood, OR 97206", room: "Room 112", grade: "4th Grade",
                subject: "Science", day: day(2), startTime: "08:15", endTime: "14:45", studentCount: 22,
                sections: [InfoSection(id: "room", title: "Classroom & Location", icon: "room",
                                       items: ["Room 112, ground floor next to the gym."], confidential: false)],
                contacts: [Contact(id: "office", name: "Main Office", role: "Front desk", phone: "555-020-1100")],
                procedures: [Procedure(id: "fire", title: "Fire drill", body: "Exit west doors to the soccer field.")]),
        Handoff(id: pastId, teacherId: UUID(), teacherName: "Daniel Ruiz", substituteId: alexId,
                substituteName: "Alex Johnson", status: .shared, school: "Oakwood Elementary School",
                address: "1450 Oakwood Lane, Maplewood, OR 97205", room: "Room 105", grade: "3rd Grade",
                subject: "Reading", day: day(-5), startTime: "08:00", endTime: "15:00", studentCount: 23,
                sections: [], contacts: [], procedures: []),
    ]

    private static func lesson(_ h: UUID, _ pos: Int, _ s: String, _ e: String, _ title: String, _ subject: String,
                               _ kind: String, _ objective: String, _ materials: [String], _ steps: [String],
                               _ early: String, _ status: LessonStatus = .notStarted, _ note: String = "") -> Lesson {
        Lesson(id: UUID(), handoffId: h, position: pos, startTime: s, endTime: e, title: title, subject: subject,
               kind: kind, objective: objective, materials: materials, instructions: steps,
               earlyFinishers: early, status: status, statusNote: note)
    }

    static let lessons: [Lesson] = [
        lesson(todayId, 0, "08:00", "08:30", "Morning Meeting & Attendance", "Homeroom", "Routine",
               "Settle students, take attendance, preview the day.",
               ["Attendance clipboard (hook by the door)", "Daily agenda on whiteboard"],
               ["Greet students at the door. Seats are assigned.", "Submit attendance on the office tablet by 8:15 AM.",
                "Read the agenda aloud and ask a student to share the question of the day."],
               "Silent reading from book bins.", .completed),
        lesson(todayId, 1, "08:30", "09:00", "Warm-Up: Equivalent Fractions", "Math", "Review",
               "Find equivalent fractions using fraction strips.",
               ["Warm-up slides (projector)", "Fraction strips (blue bin)", "Mini whiteboards"],
               ["Five-minute silent warm-up: slides 1–3.", "Cold-call volunteers to explain one answer each.",
                "Hand out fraction strips for the last ten minutes."],
               "Make three new equivalent pairs and swap with a neighbor.", .completed),
        lesson(todayId, 2, "09:00", "09:45", "Adding Fractions", "Math", "New Material",
               "Add fractions with unlike denominators.",
               ["Fractions Worksheet 4B", "Whiteboard", "Pencils"],
               ["Review the example problems on the board.", "Model 1/2 + 1/3 with a common denominator of 6.",
                "Pairs do problems 1–8, then solo on 9–12."],
               "Extra practice problems on the back.", .partial, "Finished 1–8. Problems 9–12 became homework."),
        lesson(todayId, 3, "09:45", "10:30", "Fraction Word Problems", "Math", "Independent Practice",
               "Solve two-step word problems with fractions.",
               ["Word Problem Cards (set of 12)", "Lined paper", "Highlighters"],
               ["Each student picks a card and highlights the question.", "Circulate and check that a model is drawn.",
                "Last five minutes: two students share their solution."],
               "Write your own word problem on an index card.", .inProgress),
        lesson(todayId, 4, "10:30", "11:00", "Recess & Snack", "Break", "Routine", "Outdoor play and snack.",
               ["Recess bin by the door", "Duty radio"], ["You are on duty with Mr. Reyes (Room 206)."], ""),
        lesson(todayId, 5, "11:00", "11:45", "Problem-Solving Strategies", "Math", "New Material",
               "Use \"draw a model\" and \"work backward\" strategies.",
               ["Strategy anchor chart", "Problem-Solving Packet pp. 6–7"],
               ["Think aloud through the sample problem on page 6.", "Partners try problems 1–3, then discuss."],
               "Challenge problem on page 7."),
        lesson(todayId, 6, "11:45", "12:30", "Lunch", "Break", "Routine", "Cafeteria, then quiet time.",
               ["Lunch count sheet"], ["Walk students to the cafeteria. Pick up at 12:15.", "Your lunch is 12:00–12:15."], ""),
        lesson(todayId, 7, "12:30", "13:15", "Reading Journals", "Reading", "Independent Practice",
               "Read independently and write a three-sentence response.",
               ["Reading journals (blue crate)"], ["25 minutes of silent reading.", "Response: one fact, one question, one connection."],
               "Draw a scene from your book."),
        lesson(todayId, 8, "13:15", "14:15", "Plant Life Cycles", "Science", "Review",
               "Sequence the stages of an apple tree life cycle.",
               ["Cut-and-sort sheet", "Glue sticks", "Scissors"],
               ["Read the passage aloud.", "Check sequences before students glue."], "Add a sixth stage."),
        lesson(todayId, 9, "14:15", "15:00", "Clean-Up & Dismissal", "Homeroom", "Routine",
               "Pack up and dismiss safely.", ["Dismissal list"],
               ["Students record homework in planners.", "Bus riders first; walkers leave at 2:55.",
                "Submit your end-of-day report in Hand Off."], ""),
        // Draft plan (teacher account): partially filled on purpose so the checklist has gaps.
        lesson(draftId, 0, "08:00", "08:30", "Morning Meeting", "Homeroom", "Routine", "", [],
               ["Take attendance by 8:15."], ""),
        lesson(draftId, 1, "08:30", "09:30", "Fractions Quiz", "Math", "Review", "", [], [], ""),
        // Upcoming (substitute account)
        lesson(upcomingId, 0, "08:15", "09:30", "States of Matter", "Science", "New Material",
               "Describe solids, liquids and gases.", ["Ice cubes", "Beakers"], ["Demo melting ice at the front table."], ""),
    ]

    static let notes: [LessonNote] = [
        LessonNote(id: UUID(), lessonId: lessons[1].id, authorId: alexId,
                   body: "Strips helped a lot. Most students got it by problem 4.",
                   createdAt: Calendar.current.date(bySettingHour: 8, minute: 52, second: 0, of: .now)!),
    ]

    static let reports: [Report] = [
        Report(id: UUID(), handoffId: pastId, substituteId: alexId, status: .submitted, understanding: "Most of it",
               struggled: ["Finding the main idea"], reviewNote: "A few students need help with main idea vs. detail.",
               behavior: "Good", incident: false, incidentType: "", incidentDetail: "",
               behaviorComments: "Quiet and focused during reading time.",
               additionalNotes: "Book bin 3 needs more copies of the chapter book.",
               submittedAt: Calendar.current.date(byAdding: .day, value: -5, to: .now)),
    ]

    static let materials: [Material] = [
        Material(id: UUID(), handoffId: todayId, title: "Fractions Worksheet 4B", kind: .worksheet,
                 storagePath: "sample", filename: "worksheet-4b.pdf", mimeType: "application/pdf", sizeBytes: 184_000),
        Material(id: UUID(), handoffId: todayId, title: "Seating chart", kind: .seatingChart,
                 storagePath: "sample", filename: "seating.png", mimeType: "image/png", sizeBytes: 92_000),
    ]
}
