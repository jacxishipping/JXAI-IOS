import SwiftUI

@MainActor
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()
    @State private var isShowingSplash = true

    var body: some View {
        ZStack {
            ChatView(appState: appState)
                .accessibilityHidden(appState.appLock.isLocked || isShowingSplash)

            if appState.appLock.isLocked {
                AppLockView(appLock: appState.appLock)
                    .transition(.opacity)
                    .zIndex(1)
                    .accessibilityHidden(isShowingSplash)
            }

            if isShowingSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(2)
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
                appState.appLock.handleEnteredBackground()
            case .active:
                appState.appLock.handleBecameActive()
            default:
                break
            }
        }
    }
}

#Preview {
    ContentView()
}
