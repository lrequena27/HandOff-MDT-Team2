import SwiftUI

// Teacher experience: a list of plans, and a plan editor that doubles as a
// "nothing missing" checklist. Share unlocks only when every required item is done.

struct TeacherTabs: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    @State private var store: DataStore?

    var body: some View {
        Group {
            if let store {
                TabView {
                    PlansView(profile: profile)
                        .tabItem { Label("Plans", systemImage: "list.clipboard") }
                    NavigationStack { TeacherReportsView(profile: profile) }
                        .tabItem { Label("Reports", systemImage: "tray.full") }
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

// MARK: - Plans list

struct PlansView: View {
    @Environment(DataStore.self) private var store
    let profile: Profile
    @State private var path: [UUID] = []
    @State private var creating = false
    @State private var error: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if store.handoffs.isEmpty && store.loaded {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Plan your first sub day").font(.title3.bold())
                            Text("Hand Off walks you through everything a substitute needs, and tells you if anything is missing.")
                                .foregroundStyle(.secondary)
                            Button("Start from an example") { Task { await createExample() } }
                                .buttonStyle(.primary).padding(.top, 6)
                        }
                        .padding(.vertical, 6)
                    }
                }
                let upcoming = store.handoffs.filter { !$0.isPast }
                let past = store.handoffs.filter(\.isPast)
                if !upcoming.isEmpty {
                    Section("Upcoming") { ForEach(upcoming) { PlanRow(handoff: $0) } }
                }
                if !past.isEmpty {
                    Section("Past") { ForEach(past.reversed()) { PlanRow(handoff: $0) } }
                }
                if let error = error ?? store.error { ErrorText(message: error) }
            }
            .paperBackground()
            .refreshable { await store.refresh() }
            .navigationTitle("Sub plans")
            .navigationDestination(for: UUID.self) { HandoffEditorView(handoffId: $0, profile: profile) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AccountButtonForTeacher(profile: profile) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Blank plan", systemImage: "doc") { Task { await createBlank() } }
                        Button("Start from example", systemImage: "wand.and.stars") { Task { await createExample() } }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .disabled(creating)
                    .accessibilityLabel("New plan")
                }
            }
        }
    }

    private func createBlank() async {
        creating = true; defer { creating = false }
        let h = Handoff.blank(teacher: profile)
        do {
            try await store.backend.saveHandoff(h)
            await store.refresh()
            path.append(h.id)
        } catch { self.error = "Couldn't create the plan." }
    }

    private func createExample() async {
        creating = true; defer { creating = false }
        do {
            let id = try await store.backend.createExampleHandoff()
            await store.refresh()
            path.append(id)
        } catch { self.error = "Couldn't create the example." }
    }
}

private struct AccountButtonForTeacher: View {
    let profile: Profile
    @State private var show = false
    var body: some View {
        AvatarButton(profile: profile) { show = true }
            .sheet(isPresented: $show) { AccountView(profile: profile) }
    }
}

private struct PlanRow: View {
    let handoff: Handoff
    var body: some View {
        NavigationLink(value: handoff.id) {
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text(handoff.date.formatted(.dateTime.month(.abbreviated)).uppercased())
                        .font(.caption2.weight(.heavy)).foregroundStyle(Color.apple)
                    Text(handoff.date.formatted(.dateTime.day())).font(.title3.weight(.black))
                }
                .frame(width: 46, height: 50).background(Color.creamSoft, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(handoff.title.isEmpty ? "Untitled plan" : "\(handoff.room) · \(handoff.title)")
                        .font(.body.weight(.semibold))
                    Text(handoff.substituteName ?? "No substitute yet").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if handoff.status == .shared { Pill(text: "Shared", symbol: "paperplane.fill", color: .olive) }
                else { Pill(text: "Draft", color: .brown) }
            }
        }
    }
}

// MARK: - Plan editor = checklist

struct HandoffEditorView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let handoffId: UUID
    let profile: Profile

    @State private var draft: Handoff?
    @State private var lessons: [Lesson] = []
    @State private var materials: [Material] = []
    @State private var saveTask: Task<Void, Never>?
    @State private var saveState: SaveState = .idle
    @State private var confirmDelete = false
    @State private var showProgress = false

    enum SaveState { case idle, saving, saved, failed }

    var body: some View {
        Group {
            if let draft {
                editor(draft)
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var binding: Binding<Handoff> {
        Binding(get: { draft! }, set: { draft = $0 })
    }

    @ViewBuilder
    private func editor(_ h: Handoff) -> some View {
        let items = h.readiness(lessons: lessons, materials: materials)
        let required = items.filter(\.required)
        let missing = required.filter { !$0.done }

        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(h.dayLabel.uppercased()).font(.caption.weight(.heavy)).foregroundStyle(Color.brown)
                    Text(h.title.isEmpty ? "New sub plan" : "\(h.room) · \(h.title)").font(.title2.weight(.black))
                    HStack {
                        ProgressStrip(done: required.count - missing.count, total: required.count)
                        Text("\(required.count - missing.count)/\(required.count)").font(.caption.weight(.bold).monospacedDigit())
                    }
                    Text(missing.isEmpty ? "Everything a substitute needs is here."
                                         : "\(missing.count) required \(missing.count == 1 ? "item" : "items") left before you can share.")
                        .font(.subheadline).foregroundStyle(missing.isEmpty ? Color.olive : Color.secondary)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }

            Section("Checklist") {
                ForEach(items) { item in
                    NavigationLink { destination(for: item.id) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(item.done ? Color.olive : Color.line)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.title).font(.body.weight(.semibold))
                                    if !item.required { Text("Optional").font(.caption2.weight(.bold)).foregroundStyle(.secondary) }
                                }
                                Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }

            if h.status == .shared && !lessons.isEmpty {
                Section("Live from your classroom") {
                    ForEach(lessons) { l in
                        HStack {
                            Text(Clock.display(l.startTime)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(width: 62, alignment: .leading)
                            Text(l.title).lineLimit(1)
                            Spacer()
                            StatusBadge(status: l.status)
                        }
                    }
                    Button("Refresh") { Task { lessons = (try? await store.backend.lessons(for: handoffId)) ?? lessons } }
                }
            }

            Section {
                if h.status == .draft {
                    Button {
                        draft?.status = .shared
                        saveNow()
                    } label: {
                        Label("Share with \(h.substituteName ?? "substitute")", systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.primary)
                    .disabled(!missing.isEmpty)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                } else {
                    Label("Shared with \(h.substituteName ?? "substitute")", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Color.olive)
                    Button("Stop sharing") { draft?.status = .draft; saveNow() }
                }
            } footer: {
                Text(h.status == .draft
                     ? "Your substitute sees the plan only after you share it. Changes you make later appear for them right away."
                     : "Edits you make now appear for your substitute right away.")
            }

            Section {
                Button("Delete plan", role: .destructive) { confirmDelete = true }
            }
        }
        .paperBackground()
        .toolbar {
            ToolbarItem(placement: .principal) { saveLabel }
        }
        .onChange(of: draft) { old, new in
            guard old != nil, new != nil, old != new else { return }
            scheduleSave()
        }
        .confirmationDialog("Delete this plan?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete plan", role: .destructive) {
                Task {
                    try? await store.backend.deleteHandoff(handoffId)
                    await store.refresh()
                    dismiss()
                }
            }
        } message: { Text("Lessons, files and the substitute's access are removed. This can't be undone.") }
    }

    @ViewBuilder
    private var saveLabel: some View {
        switch saveState {
        case .idle: EmptyView()
        case .saving: Text("Saving…").font(.caption).foregroundStyle(.secondary)
        case .saved: Label("Saved", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
        case .failed: Label("Not saved — check connection", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Color.appleDeep)
        }
    }

    @ViewBuilder
    private func destination(for id: String) -> some View {
        switch id {
        case "basics": BasicsEditor(handoff: binding)
        case "lessons", "instructions": ScheduleEditor(handoffId: handoffId, lessons: $lessons)
        case "room", "rules", "needs": SectionEditor(handoff: binding, sectionId: id)
        case "procedures": ProceduresEditor(handoff: binding)
        case "contacts": ContactsEditor(handoff: binding)
        case "files": TeacherFilesView(handoffId: handoffId, materials: $materials)
        case "sub": AssignSubView(handoff: binding) { await reloadFromServer() }
        default: EmptyView()
        }
    }

    private func load() async {
        guard draft == nil else {
            // Returning from a sub-editor: lessons/files may have changed.
            lessons = (try? await store.backend.lessons(for: handoffId)) ?? lessons
            return
        }
        draft = store.handoff(handoffId)
        lessons = (try? await store.backend.lessons(for: handoffId)) ?? []
        materials = (try? await store.backend.materials(for: handoffId)) ?? []
    }

    private func reloadFromServer() async {
        await store.refresh()
        if let fresh = store.handoff(handoffId) { draft = fresh }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveState = .saving
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await persist()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        saveState = .saving
        Task { await persist() }
    }

    private func persist() async {
        guard let draft else { return }
        do {
            try await store.backend.saveHandoff(draft)
            if let i = store.handoffs.firstIndex(where: { $0.id == draft.id }) { store.handoffs[i] = draft }
            saveState = .saved
        } catch {
            saveState = .failed
        }
    }
}

// MARK: - Reports received

struct TeacherReportsView: View {
    @Environment(DataStore.self) private var store
    let profile: Profile
    var body: some View {
        List {
            if store.reports.isEmpty {
                ContentUnavailableView("No reports yet", systemImage: "tray",
                                       description: Text("When your substitute submits an end-of-day report, it lands here."))
            }
            ForEach(store.reports) { r in
                let h = store.handoff(r.handoffId)
                NavigationLink { ReportReadView(report: r, handoff: h) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(h?.dayLabel ?? "Report").font(.body.weight(.semibold))
                            Spacer()
                            if r.incident { Pill(text: "Incident", symbol: "exclamationmark.triangle.fill", color: .appleDeep) }
                        }
                        Text("\(h?.substituteName ?? "Substitute") · understood \(r.understanding.lowercased()) · behavior \(r.behavior.lowercased())")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
