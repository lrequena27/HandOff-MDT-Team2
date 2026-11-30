import SwiftUI
import QuickLook

/// Loads and caches the signed-in user's hand-offs and reports.
@MainActor
@Observable
final class DataStore {
    let backend: Backend
    var handoffs: [Handoff] = []
    var reports: [Report] = []
    var loaded = false
    var error: String?

    init(backend: Backend) { self.backend = backend }

    func refresh() async {
        do {
            handoffs = try await backend.handoffs()
            reports = try await backend.reports()
            error = nil
        } catch {
            self.error = "Couldn't load your data. Pull to try again."
        }
        loaded = true
    }

    func handoff(_ id: UUID) -> Handoff? { handoffs.first { $0.id == id } }
    func report(for handoff: UUID) -> Report? { reports.first { $0.handoffId == handoff } }

    var today: Handoff? { handoffs.first(where: \.isToday) }
    var upcoming: [Handoff] { handoffs.filter { !$0.isToday && !$0.isPast } }
    var past: [Handoff] { handoffs.filter(\.isPast).reversed() }
}

// MARK: - Account sheet (both roles)

struct AccountView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppModel.faceIDKey) private var requireFaceID = false
    @State var profile: Profile
    @State private var saving = false
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Text(profile.initials).font(.title3.weight(.heavy)).foregroundStyle(Color.brown)
                            .frame(width: 56, height: 56).background(Color.cream, in: Circle())
                        VStack(alignment: .leading) {
                            Text(profile.fullName).font(.headline)
                            Text(profile.role.label).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Details") {
                    TextField("Full name", text: $profile.fullName)
                    TextField(profile.role == .teacher ? "School" : "District or schools", text: $profile.school)
                    if profile.role == .teacher { TextField("Classroom, e.g. Room 204", text: $profile.classroom) }
                    LabeledContent("Email", value: profile.email)
                }
                Section {
                    Label("Two-step sign-in is on", systemImage: "checkmark.shield.fill").foregroundStyle(Color.olive)
                    Toggle("Lock with \(AppModel.biometryName)", isOn: $requireFaceID)
                } header: {
                    Text("Security")
                } footer: {
                    Text("Locks the app if it's been in the background for more than a minute.")
                }
                if model.backend.isDemo {
                    Section { Text("Demo mode: changes are kept until you quit the app.").font(.footnote) }
                }
                Section {
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        saving = true
                        Task {
                            try? await model.updateProfile(profile)
                            saving = false
                            dismiss()
                        }
                    }
                    .disabled(saving)
                }
            }
            .confirmationDialog("Sign out of Hand Off?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Task { await model.signOut() } }
            }
        }
    }
}

// MARK: - Files list (QuickLook preview)

struct MaterialsList: View {
    let backend: Backend
    let materials: [Material]
    var onDelete: ((Material) -> Void)? = nil
    @State private var previewURL: URL?
    @State private var error: String?

    var body: some View {
        ForEach(materials) { m in
            Button { open(m) } label: {
                HStack(spacing: 12) {
                    Image(systemName: m.kind.symbol).font(.title3).foregroundStyle(Color.brown)
                        .frame(width: 40, height: 40).background(Color.creamSoft, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.title).font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                        Text("\(m.kind.label) · \(m.sizeLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "eye").foregroundStyle(.secondary)
                }
            }
            .swipeActions {
                if let onDelete { Button("Delete", role: .destructive) { onDelete(m) } }
            }
        }
        .quickLookPreview($previewURL)
        if let error { ErrorText(message: error) }
    }

    private func open(_ m: Material) {
        Task {
            do {
                let remote = try await backend.fileURL(for: m)
                if remote.isFileURL { previewURL = remote; return }
                // QuickLook needs a local file: download the signed link first.
                let (tmp, _) = try await URLSession.shared.download(from: remote)
                let local = FileManager.default.temporaryDirectory.appendingPathComponent(m.filename)
                try? FileManager.default.removeItem(at: local)
                try FileManager.default.moveItem(at: tmp, to: local)
                previewURL = local
            } catch {
                self.error = "Couldn't open that file."
            }
        }
    }
}

// MARK: - Contacts & procedures (read-only)

struct ContactRow: View {
    let contact: Contact
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name).font(.body.weight(.semibold))
                Text(contact.role).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let url = URL(string: "tel:\(contact.phone.filter { $0.isNumber || $0 == "+" })"), !contact.phone.isEmpty {
                Link(destination: url) {
                    Image(systemName: "phone.fill").foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Color.olive, in: Circle())
                }
                .accessibilityLabel("Call \(contact.name)")
            }
        }
    }
}

struct ReportReadView: View {
    let report: Report
    let handoff: Handoff?

    var body: some View {
        List {
            if let handoff {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(handoff.room) · \(handoff.title)").font(.headline)
                        Text("\(handoff.school) · \(handoff.dayLabel)").font(.subheadline).foregroundStyle(.secondary)
                        if let s = handoff.substituteName { Text("Covered by \(s)").font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
            }
            Section("Learning") {
                LabeledContent("Understood the material", value: report.understanding.isEmpty ? "—" : report.understanding)
                if !report.struggled.isEmpty { LabeledContent("Struggled with", value: report.struggled.joined(separator: ", ")) }
                if !report.reviewNote.isEmpty { Text(report.reviewNote) }
            }
            Section("Behavior") {
                LabeledContent("Overall", value: report.behavior.isEmpty ? "—" : report.behavior)
                if !report.behaviorComments.isEmpty { Text(report.behaviorComments) }
            }
            if report.incident {
                Section {
                    Text(report.incidentType).font(.headline)
                    Text(report.incidentDetail)
                } header: {
                    Label("Incident", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.appleDeep)
                }
            }
            if !report.additionalNotes.isEmpty { Section("Other notes") { Text(report.additionalNotes) } }
            if let at = report.submittedAt {
                Section { Text("Submitted \(at.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .paperBackground()
        .navigationTitle("End-of-day report")
        .navigationBarTitleDisplayMode(.inline)
    }
}
