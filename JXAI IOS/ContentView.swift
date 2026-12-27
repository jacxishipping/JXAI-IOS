import SwiftUI

@MainActor
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var appState = AppState()
    @State private var isShowingSplash = true

    var body: some View {
        ZStack {
            mainContent
                .accessibilityHidden(
                    appState.appLock.isLocked || isShowingSplash || scenePhase != .active
                )

            if scenePhase != .active {
                PrivacyCoverView()
                    .zIndex(1)
                    .accessibilityHidden(appState.appLock.isLocked || isShowingSplash)
            }

            if appState.appLock.isLocked {
                AppLockView(appLock: appState.appLock)
                    .transition(.opacity)
                    .zIndex(2)
                    .accessibilityHidden(isShowingSplash)
            }

            if isShowingSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.appLock.isLocked)
        .task {
            await appState.restore()
        }
        .task {
            try? await Task.sleep(for: .seconds(1.35))
            withAnimation(.easeOut(duration: 0.4)) {
                isShowingSplash = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                if appState.appLock.isLockEnabled {
                    appState.stopGeneration()
                }
                appState.persistStateForBackground()
                IdleTimerCoordinator.shared.setActive(false, for: "generation")
                appState.appLock.handleEnteredBackground()
            case .active:
                appState.appLock.handleBecameActive()
                if appState.isGenerating {
                    IdleTimerCoordinator.shared.setActive(true, for: "generation")
                }
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                ConversationHistoryView(appState: appState, context: .sidebar)
                    .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 420)
            } detail: {
                ChatView(appState: appState)
                    .toolbar(.hidden, for: .navigationBar)
            }
        } else {
            ChatView(appState: appState)
        }
    }
}

#Preview {
    ContentView()
}
