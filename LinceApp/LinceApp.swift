import SwiftUI
import LinceCore

@main
struct LinceApp: App {
    @StateObject private var viewModel = LinceAppViewModel()
    @AppStorage("lince.hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var previewingHomeWithoutKeyboard = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if ProcessInfo.processInfo.arguments.contains("-openTypingTest") {
                    NavigationStack {
                        SandboxTypingView()
                    }
                } else if hasCompletedOnboarding || previewingHomeWithoutKeyboard {
                    HomeView(viewModel: viewModel)
                } else {
                    WelcomeView(
                        viewModel: viewModel,
                        onCompleteEnabled: {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                hasCompletedOnboarding = true
                            }
                        },
                        onPreviewHome: {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                previewingHomeWithoutKeyboard = true
                            }
                        }
                    )
                }
            }
            .task {
                await viewModel.autoDeployIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    viewModel.refreshStatus()
                    if viewModel.isKeyboardEnabled && previewingHomeWithoutKeyboard {
                        hasCompletedOnboarding = true
                    }
                }
            }
        }
    }
}
