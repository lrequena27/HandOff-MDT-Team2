import SwiftUI

// Substitute experience: three tabs, one clear "what now?" card, everything else one tap away.

struct SubstituteTabs: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    @State private var store: DataStore?

    var body: some View {
        Group {
            if let store {
                TabView {
                    NavigationStack { SubTodayView(profile: profile) }
                        .tabItem { Label("Today", systemImage: "sun.max") }
                    NavigationStack { SubScheduleView(profile: profile) }
                        .tabItem { Label("Schedule", systemImage: "calendar") }
                    NavigationStack { SubReportsView(profile: profile) }
                        .tabItem { Label("Reports", systemImage: "doc.text") }
                }
                .environment(store)
            } else {
                ProgressView()
            }
        }
        .task {
            let s = DataStore(backend: model.backend)
            await s.refresh()
            store = s
        }
    }
}

/// Toolbar avatar → account sheet. Shared by every root screen.
struct AccountToolbar: ViewModifier {
    let profile: Profile
    @State private var showAccount = false
    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { AvatarButton(profile: profile) { showAccount = true } }
            }
            .sheet(isPresented: $showAccount) { AccountView(profile: profile) }
    }
}

extension View {
    func accountToolbar(_ profile: Profile) -> some View { modifier(AccountToolbar(profile: profile)) }
}

// MARK: - Today

struct SubTodayView: View {
    @Environment(DataStore.self) private var store
    let profile: Profile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                        .font(.caption.weight(.heavy)).foregroundStyle(Color.brown)
                    Text("\(greeting), \(profile.firstName)").font(.largeTitle.weight(.black))
                }

                if let today = store.today {
                    HandoffDayContent(handoff: today, profile: profile)
                } else {
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "cup.and.saucer").font(.title).foregroundStyle(Color.brown)
                            Text("No class today").font(.title3.bold())
                            if let next = store.upcoming.first {
                                Text("Next up: \(next.room) at \(next.school), \(next.shortDay).")
                                    .foregroundStyle(.secondary)
                                NavigationLink("View plan") { HandoffDayScreen(handoff: next, profile: profile) }
                                    .font(.subheadline.weight(.bold)).padding(.top, 4)
                            } else {
                                Text("When a teacher shares a plan with you, it shows up here.").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let error = store.error { ErrorText(message: error) }
            }
            .padding(20)
        }
        .refreshable { await store.refresh() }
        .background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top) {
            HStack { Spacer(); AccountButtonInline(profile: profile) }.padding(.horizontal, 20).padding(.top, 4)
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        return h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
    }
}

private struct AccountButtonInline: View {
    let profile: Profile
    @State private var show = false
    var body: some View {
        AvatarButton(profile: profile) { show = true }
            .sheet(isPresented: $show) { AccountView(profile: profile) }
    }
}

/// Pushed screen for a non-today hand-off.
struct HandoffDayScreen: View {
    @Environment(DataStore.self) private var store
    let handoff: Handoff
    let profile: Profile
    var body: some View {
        ScrollView {
            HandoffDayContent(handoff: handoff, profile: profile).padding(20)
        }
        .background(Color.paper.ignoresSafeArea())
        .navigationTitle(handoff.shortDay)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The heart of the substitute app: where you are, what's happening now, the day at a glance.
struct HandoffDayContent: View {
    @Environment(DataStore.self) private var store
    let handoff: Handoff
    let profile: Profile
    @State private var lessons: [Lesson] = []
    @State private var materials: [Material] = []

    private var done: Int { lessons.filter { $0.status == .completed || $0.status == .partial }.count }
    private var current: Lesson? {
        guard handoff.isToday else { return nil }
        let now = Clock.nowMinutes
        return lessons.first { Clock.minutes($0.startTime) <= now && now < Clock.minutes($0.endTime) }
            ?? lessons.first { $0.status == .notStarted || $0.status == .inProgress }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Where
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(handoff.room) · \(handoff.title)").font(.title3.weight(.heavy))
                    Label(handoff.school, systemImage: "building.2").font(.subheadline)
                    Label("\(handoff.hours) · \(handoff.studentCount) students", systemImage: "clock").font(.subheadline)
                    Label("From \(handoff.teacherName)", systemImage: "person").font(.subheadline)
                    if !lessons.isEmpty {
                        ProgressStrip(done: done, total: lessons.count).padding(.top, 4)
                        Text("\(done) of \(lessons.count) done").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(Color.ink)
            }

            // Now
            if let current {
                NavigationLink {
                    LessonDetailView(lesson: current, canEdit: true) { await reload() }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isLive(current) ? "HAPPENING NOW" : "UP NEXT").font(.caption.weight(.heavy)).opacity(0.85)
                        Text(current.title).font(.title2.weight(.black)).multilineTextAlignment(.leading)
                        Text(current.hours).font(.subheadline.weight(.semibold)).opacity(0.9)
                        if let first = current.instructions.first {
                            Text(first).font(.subheadline).opacity(0.9).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        HStack { Spacer(); Text("Open lesson").font(.subheadline.weight(.bold)); Image(systemName: "arrow.right") }
                    }
                    .foregroundStyle(.white)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.apple, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }

            // Quick access
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    tile("Classroom", "door.left.hand.open") { ClassroomInfoView(handoff: handoff) }
                    tile("Emergency", "cross.case") { EmergencyView(handoff: handoff) }
                }
                GridRow {
                    tile("Files (\(materials.count))", "paperclip") { FilesView(handoff: handoff, materials: materials) }
                    tile(reportLabel, "checkmark.seal") { ReportFormView(handoff: handoff, lessons: lessons, profile: profile) }
                }
            }

            // Day at a glance
            VStack(alignment: .leading, spacing: 0) {
                Text("The day").font(.headline).padding(.bottom, 8)
                ForEach(lessons) { lesson in
                    NavigationLink {
                        LessonDetailView(lesson: lesson, canEdit: true) { await reload() }
                    } label: {
                        HStack(spacing: 12) {
                            Text(Clock.display(lesson.startTime)).font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
                            Image(systemName: lesson.status.symbol).foregroundStyle(lesson.status.color)
                            Text(lesson.title).font(.body.weight(lesson.id == current?.id ? .bold : .regular))
                                .foregroundStyle(lesson.isBreak ? Color.secondary : Color.ink).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                    }
                    if lesson.id != lessons.last?.id { Divider() }
                }
            }
        }
        .task(id: handoff.id) { await reload() }
    }

    private var reportLabel: String {
        switch store.report(for: handoff.id)?.status {
        case .submitted: "Report sent"
        case .draft: "Finish report"
        case nil: "End-of-day report"
        }
    }

    private func isLive(_ l: Lesson) -> Bool {
        let now = Clock.nowMinutes
        return Clock.minutes(l.startTime) <= now && now < Clock.minutes(l.endTime)
    }

    private func tile<D: View>(_ title: String, _ symbol: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Color.brown)
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.creamSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func reload() async {
        lessons = (try? await store.backend.lessons(for: handoff.id)) ?? lessons
        materials = (try? await store.backend.materials(for: handoff.id)) ?? materials
        store.reports = (try? await store.backend.reports()) ?? store.reports
    }
}

// MARK: - Lesson

struct LessonDetailView: View {
    @Environment(DataStore.self) private var store
    @State var lesson: Lesson
    let canEdit: Bool
    var onChange: () async -> Void = {}
    @State private var notes: [LessonNote] = []
    @State private var newNote = ""
    @State private var partialNote = ""
    @State private var checked: Set<String> = []
    @State private var error: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Pill(text: lesson.kind, color: .brown); Pill(text: lesson.hours, color: .secondary) }
                    Text(lesson.title).font(.title2.weight(.black))
                    if !lesson.objective.isEmpty { Text(lesson.objective).foregroundStyle(.secondary) }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }

            if canEdit {
                Section("How it went") {
                    Picker("Status", selection: Binding(get: { lesson.status }, set: { setStatus($0) })) {
                        ForEach(LessonStatus.allCases) { Label($0.short, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.menu)
                    if lesson.status == .partial {
                        TextField("What didn't get done?", text: $partialNote, axis: .vertical)
                            .onSubmit { setStatus(.partial) }
                        Button("Save note") { setStatus(.partial) }.disabled(partialNote == lesson.statusNote)
                    }
                    ErrorText(message: error)
                }
            }

            if !lesson.instructions.isEmpty {
                Section("Steps") {
                    ForEach(Array(lesson.instructions.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(i + 1)").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Color.brown, in: Circle())
                            Text(step)
                        }
                    }
                }
            }

            if !lesson.materials.isEmpty {
                Section("You'll need") {
                    ForEach(lesson.materials, id: \.self) { item in
                        Button {
                            if checked.contains(item) { checked.remove(item) } else { checked.insert(item) }
                        } label: {
                            Label(item, systemImage: checked.contains(item) ? "checkmark.square.fill" : "square")
                                .foregroundStyle(checked.contains(item) ? Color.olive : Color.ink)
                        }
                    }
                }
            }

            if !lesson.earlyFinishers.isEmpty {
                Section("Early finishers") { Text(lesson.earlyFinishers) }
            }

            Section("Notes for the teacher") {
                ForEach(notes) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.body)
                        Text(note.createdAt.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if canEdit {
                    HStack {
                        TextField("Add a quick note…", text: $newNote, axis: .vertical)
                        Button { addNote() } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                            .disabled(newNote.trimmed.isEmpty)
                            .accessibilityLabel("Add note")
                    }
                }
            }
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .task {
            partialNote = lesson.statusNote
            notes = (try? await store.backend.notes(for: lesson.id)) ?? []
        }
    }

    private func setStatus(_ status: LessonStatus) {
        let previous = lesson.status
        lesson.status = status
        let note = status == .partial ? partialNote : ""
        Task {
            do {
                try await store.backend.setLessonStatus(lesson.id, status: status, note: note)
                lesson.statusNote = note
                error = nil
                await onChange()
            } catch {
                lesson.status = previous
                self.error = "Couldn't save. Check your connection."
            }
        }
    }

    private func addNote() {
        let body = newNote.trimmed
        guard !body.isEmpty else { return }
        newNote = ""
        Task {
            try? await store.backend.addNote(to: lesson.id, body: body)
            notes = (try? await store.backend.notes(for: lesson.id)) ?? notes
        }
    }
}

// MARK: - Classroom / Emergency / Files

struct ClassroomInfoView: View {
    let handoff: Handoff
    var body: some View {
        List {
            Section {
                LabeledContent("Room", value: handoff.room)
                LabeledContent("Students", value: "\(handoff.studentCount)")
                if !handoff.address.isEmpty { Text(handoff.address).font(.subheadline).foregroundStyle(.secondary) }
            }
            ForEach(handoff.sections.filter { !$0.items.isEmpty }) { section in
                Section {
                    ForEach(section.items, id: \.self) { Text($0) }
                } header: {
                    HStack {
                        Label(section.title, systemImage: section.symbol)
                        if section.confidential { Spacer(); Label("Private", systemImage: "lock.fill").labelStyle(.titleAndIcon) }
                    }
                } footer: {
                    if section.confidential { Text("Confidential. Don't share or write this down.") }
                }
            }
        }
        .paperBackground()
        .navigationTitle("Classroom")
    }
}

struct EmergencyView: View {
    let handoff: Handoff
    var body: some View {
        List {
            Section("Who to call") {
                ForEach(handoff.contacts) { ContactRow(contact: $0) }
                if handoff.contacts.isEmpty { Text("No contacts listed. Call the school's main office.").foregroundStyle(.secondary) }
            }
            Section("Procedures") {
                ForEach(handoff.procedures) { p in
                    DisclosureGroup {
                        Text(p.body).padding(.vertical, 4)
                    } label: {
                        Text(p.title).font(.body.weight(.semibold))
                    }
                }
            }
        }
        .paperBackground()
        .navigationTitle("Emergency")
    }
}

struct FilesView: View {
    @Environment(DataStore.self) private var store
    let handoff: Handoff
    let materials: [Material]
    var body: some View {
        List {
            if materials.isEmpty {
                ContentUnavailableView("No files", systemImage: "paperclip", description: Text("The teacher hasn't attached any files."))
            } else {
                MaterialsList(backend: store.backend, materials: materials)
            }
        }
        .paperBackground()
        .navigationTitle("Files")
    }
}

// MARK: - End-of-day report

struct ReportFormView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let handoff: Handoff
    let lessons: [Lesson]
    let profile: Profile
    @State private var report: Report?
    @State private var busy = false
    @State private var error: String?
    @State private var confirmSubmit = false

    var body: some View {
        Group {
            if let report, report.status == .submitted {
                ReportReadView(report: report, handoff: handoff)
            } else if report != nil {
                form
            } else {
                ProgressView()
            }
        }
        .task {
            report = store.report(for: handoff.id) ?? Report.blank(handoff: handoff.id, substitute: profile.id)
        }
    }

    private var binding: Binding<Report> {
        Binding(get: { report ?? .blank(handoff: handoff.id, substitute: profile.id) }, set: { report = $0 })
    }

    private var unfinished: [Lesson] { lessons.filter { $0.status == .notStarted || $0.status == .inProgress } }

    private var form: some View {
        Form {
            if !unfinished.isEmpty {
                Section {
                    Label("\(unfinished.count) lessons still marked not done. Update them so the teacher knows where to pick up.",
                          systemImage: "info.circle")
                        .font(.subheadline)
                }
            }
            Section("How much did students understand?") {
                Picker("Understanding", selection: binding.understanding) {
                    Text("Choose…").tag("")
                    ForEach(Report.understandingOptions, id: \.self) { Text($0).tag($0) }
                }
                TextField("Topics to review (optional)", text: binding.reviewNote, axis: .vertical)
            }
            Section("Behavior") {
                Picker("Overall", selection: binding.behavior) {
                    Text("Choose…").tag("")
                    ForEach(Report.behaviorOptions, id: \.self) { Text($0).tag($0) }
                }
                TextField("Shout-outs or concerns (optional)", text: binding.behaviorComments, axis: .vertical)
                Toggle("Something happened that needs follow-up", isOn: binding.incident)
                if binding.wrappedValue.incident {
                    Picker("Type", selection: binding.incidentType) {
                        Text("Choose…").tag("")
                        ForEach(Report.incidentTypes, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("What happened, when, who was involved", text: binding.incidentDetail, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            Section("Anything else?") {
                TextField("Notes for the teacher", text: binding.additionalNotes, axis: .vertical).lineLimit(2...8)
            }
            Section {
                ErrorText(message: error)
                Button("Submit report") { confirmSubmit = true }
                    .buttonStyle(.primary).disabled(busy)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                Button("Save draft") { Task { await save(submit: false) } }
                    .frame(maxWidth: .infinity).disabled(busy)
            }
        }
        .paperBackground()
        .navigationTitle("End-of-day report")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Send this report to \(handoff.teacherName)?", isPresented: $confirmSubmit, titleVisibility: .visible) {
            Button("Submit") { Task { await save(submit: true) } }
        } message: {
            Text("You can't edit it after it's sent.")
        }
    }

    private func save(submit: Bool) async {
        guard var r = report else { return }
        if submit {
            guard !r.understanding.isEmpty, !r.behavior.isEmpty else {
                error = "Choose how much students understood and how behavior was."
                return
            }
            if r.incident && (r.incidentType.isEmpty || r.incidentDetail.trimmed.isEmpty) {
                error = "Describe the incident so the teacher can follow up."
                return
            }
            r.status = .submitted
            r.submittedAt = .now
        }
        busy = true
        defer { busy = false }
        do {
            try await store.backend.saveReport(r)
            report = r
            error = nil
            await store.refresh()
            if submit { dismiss() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Schedule & Reports tabs

struct SubScheduleView: View {
    @Environment(DataStore.self) private var store
    let profile: Profile
    var body: some View {
        List {
            if let today = store.today {
                Section("Today") { row(today) }
            }
            Section("Coming up") {
                if store.upcoming.isEmpty { Text("Nothing scheduled yet.").foregroundStyle(.secondary) }
                ForEach(store.upcoming) { row($0) }
            }
            if !store.past.isEmpty {
                Section("Past") { ForEach(store.past) { row($0) } }
            }
        }
        .paperBackground()
        .refreshable { await store.refresh() }
        .navigationTitle("Schedule")
        .accountToolbar(profile)
    }

    private func row(_ h: Handoff) -> some View {
        NavigationLink { HandoffDayScreen(handoff: h, profile: profile) } label: {
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text(h.date.formatted(.dateTime.month(.abbreviated)).uppercased()).font(.caption2.weight(.heavy)).foregroundStyle(Color.apple)
                    Text(h.date.formatted(.dateTime.day())).font(.title3.weight(.black))
                }
                .frame(width: 46, height: 50).background(Color.creamSoft, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(h.room) · \(h.title)").font(.body.weight(.semibold))
                    Text("\(h.school) · \(h.hours)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

struct SubReportsView: View {
    @Environment(DataStore.self) private var store
    let profile: Profile
    var body: some View {
        List {
            if store.reports.isEmpty {
                ContentUnavailableView("No reports yet", systemImage: "doc.text",
                                       description: Text("Your end-of-day reports will be kept here."))
            }
            ForEach(store.reports) { r in
                let h = store.handoff(r.handoffId)
                NavigationLink {
                    if r.status == .submitted { ReportReadView(report: r, handoff: h) }
                    else if let h { ReportFormView(handoff: h, lessons: [], profile: profile) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.map { "\($0.room) · \($0.title)" } ?? "Report").font(.body.weight(.semibold))
                            Text(h?.dayLabel ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Pill(text: r.status == .submitted ? "Sent" : "Draft", color: r.status == .submitted ? .olive : .brown)
                    }
                }
            }
        }
        .paperBackground()
        .refreshable { await store.refresh() }
        .navigationTitle("Reports")
        .accountToolbar(profile)
    }
}
