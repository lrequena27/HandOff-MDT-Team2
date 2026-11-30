import SwiftUI
import UniformTypeIdentifiers

// Small focused editors, one per checklist item. Each edits the plan through a
// binding; the plan editor autosaves.

// MARK: - Basics

struct BasicsEditor: View {
    @Binding var handoff: Handoff

    var body: some View {
        Form {
            Section("Where") {
                TextField("School", text: $handoff.school)
                TextField("Address (optional)", text: $handoff.address)
                TextField("Room, e.g. Room 204", text: $handoff.room)
            }
            Section("Class") {
                TextField("Grade, e.g. 5th Grade", text: $handoff.grade)
                TextField("Subject, e.g. Math", text: $handoff.subject)
                Stepper("\(handoff.studentCount) students", value: $handoff.studentCount, in: 0...60)
            }
            Section("When") {
                DatePicker("Date", selection: dayBinding, displayedComponents: .date)
                DatePicker("Starts", selection: timeBinding(\.startTime), displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: timeBinding(\.endTime), displayedComponents: .hourAndMinute)
            }
        }
        .paperBackground()
        .navigationTitle("Day, room & times")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var dayBinding: Binding<Date> {
        Binding(get: { handoff.date }, set: { handoff.day = DateFormatter.isoDay.string(from: $0) })
    }

    private func timeBinding(_ key: WritableKeyPath<Handoff, String>) -> Binding<Date> {
        Binding(get: { Clock.date(handoff[keyPath: key]) }, set: { handoff[keyPath: key] = Clock.hhmm($0) })
    }
}

// MARK: - Reusable list-of-lines editor

struct StringListEditor: View {
    @Binding var items: [String]
    let placeholder: String
    let addLabel: String

    var body: some View {
        ForEach(items.indices, id: \.self) { i in
            TextField(placeholder, text: Binding(
                get: { i < items.count ? items[i] : "" },
                set: { if i < items.count { items[i] = $0 } }
            ), axis: .vertical)
        }
        .onDelete { items.remove(atOffsets: $0) }
        .onMove { items.move(fromOffsets: $0, toOffset: $1) }
        Button(addLabel, systemImage: "plus") { items.append("") }
    }
}

// MARK: - Schedule

struct ScheduleEditor: View {
    @Environment(DataStore.self) private var store
    let handoffId: UUID
    @Binding var lessons: [Lesson]
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach($lessons) { $lesson in
                    NavigationLink { LessonEditorView(lesson: $lesson) } label: {
                        HStack(spacing: 12) {
                            Text(Clock.display(lesson.startTime)).font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lesson.title.isEmpty ? "Untitled block" : lesson.title).font(.body.weight(.semibold))
                                if !lesson.isBreak && lesson.instructions.isEmpty {
                                    Label("Add instructions", systemImage: "exclamationmark.circle")
                                        .font(.caption.weight(.semibold)).foregroundStyle(Color.appleDeep)
                                }
                            }
                        }
                    }
                }
                .onDelete(perform: delete)
                .onMove(perform: move)
            } footer: {
                Text("Add every block of the day, including breaks, so your substitute always knows what's next.")
            }
            Section {
                Button("Add a block", systemImage: "plus") { add() }
            }
            if let error { ErrorText(message: error) }
        }
        .paperBackground()
        .navigationTitle("Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }

    private func add() {
        let new = Lesson.blank(handoff: handoffId, position: lessons.count, after: lessons.last)
        lessons.append(new)
        Task { await save([new]) }
    }

    private func delete(_ offsets: IndexSet) {
        let ids = offsets.map { lessons[$0].id }
        lessons.remove(atOffsets: offsets)
        Task {
            for id in ids { try? await store.backend.deleteLesson(id) }
        }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        lessons.move(fromOffsets: from, toOffset: to)
        for i in lessons.indices { lessons[i].position = i }
        Task { await save(lessons) }
    }

    private func save(_ items: [Lesson]) async {
        do {
            for l in items { try await store.backend.saveLesson(l) }
            error = nil
        } catch {
            self.error = "Couldn't save the schedule."
        }
    }
}

struct LessonEditorView: View {
    @Environment(DataStore.self) private var store
    @Binding var lesson: Lesson
    @State private var saveTask: Task<Void, Never>?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                TextField("Title, e.g. Adding Fractions", text: $lesson.title)
                TextField("Subject", text: $lesson.subject)
                Picker("Type", selection: $lesson.kind) {
                    ForEach(Lesson.kinds, id: \.self) { Text($0).tag($0) }
                }
                DatePicker("Starts", selection: time(\.startTime), displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: time(\.endTime), displayedComponents: .hourAndMinute)
            }
            Section("Goal") {
                TextField("What students should be able to do", text: $lesson.objective, axis: .vertical)
            }
            Section {
                StringListEditor(items: $lesson.instructions, placeholder: "Step", addLabel: "Add a step")
            } header: {
                Text("Step-by-step instructions")
            } footer: {
                Text("Write it like a recipe: what to say, what to hand out, what students do.")
            }
            Section("Materials") {
                StringListEditor(items: $lesson.materials, placeholder: "Item and where to find it", addLabel: "Add material")
            }
            Section("If students finish early") {
                TextField("Optional", text: $lesson.earlyFinishers, axis: .vertical)
            }
            if failed { ErrorText(message: "Not saved — check your connection.") }
        }
        .paperBackground()
        .navigationTitle(lesson.title.isEmpty ? "New block" : lesson.title)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: lesson) { _, _ in scheduleSave() }
        .onDisappear { flush() }
    }

    private func time(_ key: WritableKeyPath<Lesson, String>) -> Binding<Date> {
        Binding(get: { Clock.date(lesson[keyPath: key]) }, set: { lesson[keyPath: key] = Clock.hhmm($0) })
    }

    private func cleaned() -> Lesson {
        var l = lesson
        l.instructions = l.instructions.map(\.trimmed).filter { !$0.isEmpty }
        l.materials = l.materials.map(\.trimmed).filter { !$0.isEmpty }
        return l
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            do { try await store.backend.saveLesson(cleaned()); failed = false } catch { failed = true }
        }
    }

    private func flush() {
        saveTask?.cancel()
        let final = cleaned()
        lesson = final
        Task { try? await store.backend.saveLesson(final) }
    }
}

// MARK: - Info sections

struct SectionEditor: View {
    @Binding var handoff: Handoff
    let sectionId: String

    private var index: Int? { handoff.sections.firstIndex { $0.id == sectionId } }

    var body: some View {
        Form {
            if let i = index {
                Section {
                    StringListEditor(items: $handoff.sections[i].items, placeholder: placeholder, addLabel: "Add a line")
                } footer: {
                    Text(footer)
                }
            }
        }
        .paperBackground()
        .navigationTitle(handoff.sections.first { $0.id == sectionId }?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .onAppear {
            // Older plans may not have this section yet.
            if index == nil {
                let defaults = Handoff.blank(teacher: Profile(id: UUID(), email: "", fullName: "", role: .teacher, school: "", classroom: "")).sections
                if let s = defaults.first(where: { $0.id == sectionId }) { handoff.sections.append(s) }
            }
        }
    }

    private var placeholder: String {
        switch sectionId {
        case "room": "e.g. Seating chart is in the red folder"
        case "rules": "e.g. Ring the chime for transitions"
        case "needs": "e.g. Maya R.: extra time on written work"
        default: "Add a note"
        }
    }

    private var footer: String {
        switch sectionId {
        case "needs": "Kept private: only you and the substitute you share with can see this. Include allergies, medical needs and accommodations."
        case "room": "Where things are: seating chart, attendance, restroom passes, supplies."
        default: "One idea per line keeps it easy to scan."
        }
    }
}

// MARK: - Procedures

struct ProceduresEditor: View {
    @Binding var handoff: Handoff

    var body: some View {
        Form {
            ForEach($handoff.procedures) { $p in
                Section {
                    TextField("Title, e.g. Fire drill", text: $p.title)
                    TextField("What to do", text: $p.body, axis: .vertical).lineLimit(2...8)
                    Button("Remove", role: .destructive) { handoff.procedures.removeAll { $0.id == p.id } }
                }
            }
            Section {
                Menu {
                    ForEach(templates, id: \.title) { t in
                        Button(t.title) { handoff.procedures.append(Procedure(id: UUID().uuidString, title: t.title, body: t.body)) }
                    }
                    Button("Blank") { handoff.procedures.append(Procedure(id: UUID().uuidString, title: "", body: "")) }
                } label: {
                    Label("Add a procedure", systemImage: "plus")
                }
            } footer: {
                Text("Templates are a starting point. Edit them to match your school's plan.")
            }
        }
        .paperBackground()
        .navigationTitle("Emergency procedures")
        .navigationBarTitleDisplayMode(.inline)
    }

    private let templates: [Procedure] = [
        Procedure(id: "fire", title: "Fire drill / evacuation", body: "Take the attendance list. Exit by the ___ door to ___. Count heads and report to ___."),
        Procedure(id: "lockdown", title: "Lockdown", body: "Lock the door, lights off, students away from windows. Stay silent until an administrator gives the all clear."),
        Procedure(id: "medical", title: "Medical concern", body: "Call the health office at ___. Never send an ill student alone."),
    ]
}

// MARK: - Contacts

struct ContactsEditor: View {
    @Binding var handoff: Handoff

    var body: some View {
        Form {
            ForEach($handoff.contacts) { $c in
                Section {
                    TextField("Name", text: $c.name)
                    TextField("Role, e.g. Next door, Room 206", text: $c.role)
                    TextField("Phone", text: $c.phone).keyboardType(.phonePad)
                    Button("Remove", role: .destructive) { handoff.contacts.removeAll { $0.id == c.id } }
                }
            }
            Section {
                Button("Add a contact", systemImage: "plus") {
                    handoff.contacts.append(Contact(id: UUID().uuidString, name: "", role: "", phone: ""))
                }
            } footer: {
                Text("Include the main office and a teacher nearby who can help.")
            }
        }
        .paperBackground()
        .navigationTitle("Who to call")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Files

struct TeacherFilesView: View {
    @Environment(DataStore.self) private var store
    let handoffId: UUID
    @Binding var materials: [Material]
    @State private var pendingKind: MaterialKind = .worksheet
    @State private var picking = false
    @State private var uploading = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                if materials.isEmpty {
                    Text("No files yet.").foregroundStyle(.secondary)
                }
                MaterialsList(backend: store.backend, materials: materials) { m in
                    Task {
                        try? await store.backend.deleteMaterial(m)
                        materials.removeAll { $0.id == m.id }
                    }
                }
            } footer: {
                Text("PDF, Word, Excel, PowerPoint, text or images, up to 10 MB.")
            }
            Section {
                Menu {
                    ForEach(MaterialKind.allCases) { kind in
                        Button(kind.label, systemImage: kind.symbol) { pendingKind = kind; picking = true }
                    }
                } label: {
                    if uploading { ProgressView() } else { Label("Upload a file", systemImage: "square.and.arrow.up") }
                }
                .disabled(uploading)
                ErrorText(message: error)
            }
        }
        .paperBackground()
        .navigationTitle("Files")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [.pdf, .image, .plainText, .spreadsheet, .presentation, .data]) { result in
            guard case let .success(url) = result else { return }
            upload(url)
        }
    }

    private func upload(_ url: URL) {
        uploading = true
        error = nil
        Task {
            defer { uploading = false }
            do {
                let title = url.deletingPathExtension().lastPathComponent
                try await store.backend.uploadMaterial(handoff: handoffId, title: title, kind: pendingKind, fileURL: url)
                materials = try await store.backend.materials(for: handoffId)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Substitute

struct AssignSubView: View {
    @Environment(DataStore.self) private var store
    @Binding var handoff: Handoff
    var onAssigned: () async -> Void
    @State private var email = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            if let name = handoff.substituteName {
                Section("Covering this day") {
                    Label(name, systemImage: "person.crop.circle.badge.checkmark").foregroundStyle(Color.olive)
                }
            }
            Section {
                TextField("Substitute's email", text: $email)
                    .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    assign()
                } label: {
                    if busy { ProgressView() } else { Text(handoff.substituteName == nil ? "Assign" : "Change substitute") }
                }
                .disabled(busy || email.trimmed.isEmpty)
                ErrorText(message: error)
            } header: {
                Text(handoff.substituteName == nil ? "Who's covering?" : "Someone else")
            } footer: {
                Text("They need a Hand Off substitute account with this email. They'll see the plan once you share it.")
            }
        }
        .paperBackground()
        .navigationTitle("Substitute")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func assign() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let result = try await store.backend.assignSubstitute(handoff: handoff.id, email: email)
                handoff.substituteName = result.name
                if let id = result.id { handoff.substituteId = id }
                email = ""
                await onAssigned()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
