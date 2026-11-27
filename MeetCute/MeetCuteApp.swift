import SwiftUI

@main
struct MeetCuteApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.profile == nil {
                OnboardingView()
            } else if let finding = model.finding {
                FindingView(context: finding, finder: model.finder)
            } else {
                NavigationStack {
                    HomeView()
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let waver = model.incomingWaver {
                        IncomingWaveBanner(person: waver)
                    }
                }
            }
        }
        .animation(.default, value: model.finding)
        .animation(.default, value: model.incomingWaver?.id)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                model.appMovedToBackground()
            }
        }
    }
}
