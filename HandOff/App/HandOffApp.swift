import SwiftUI

@main
struct HandOffApp: App {
    @State private var model = AppModel(backend: Config.makeBackend())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(.apple)
                .fontDesign(.rounded)
                .preferredColorScheme(.light)   // the cream design is light-only
                .onChange(of: scenePhase) { _, phase in model.scenePhaseChanged(phase) }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isRestoring {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
            } else {
                switch model.step {
                case .signedOut, .awaitingEmailConfirmation:
                    SignInView()
                case .needsMFAEnroll:
                    MFAEnrollView()
                case .needsMFAVerify(let factorId):
                    MFAVerifyView(factorId: factorId)
                case .signedIn(let profile):
                    Group {
                        if profile.role == .teacher { TeacherTabs(profile: profile) }
                        else { SubstituteTabs(profile: profile) }
                    }
                    .overlay { if model.isLocked { LockView() } }
                }
            }
        }
        .animation(.default, value: model.step)
        .task { await model.restore() }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Color.brown)
            Text("Hand Off is locked").font(.title2.bold())
            Button("Unlock with \(AppModel.biometryName)") { Task { await model.unlock() } }
                .buttonStyle(.primary).padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.paper)
        .task { await model.unlock() }
    }
}
