import SwiftUI

@MainActor
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()

    var body: some View {
        ZStack {
            ChatView(appState: appState)
                .accessibilityHidden(appState.appLock.isLocked)

            if appState.appLock.isLocked {
                AppLockView(appLock: appState.appLock)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.appLock.isLocked)
        .task {
            await appState.restore()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                if appState.appLock.isLockEnabled {
                    appState.stopGeneration()
                }
                appState.persistStateForBackground()
                appState.appLock.lockIfEnabled()
            }
        }
    }
}

#Preview {
    ContentView()
}
