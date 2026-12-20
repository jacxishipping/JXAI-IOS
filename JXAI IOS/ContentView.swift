import SwiftUI

@MainActor
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()

    var body: some View {
        ChatView(appState: appState)
            .task {
                await appState.restore()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    appState.persistStateForBackground()
                }
            }
    }
}

#Preview {
    ContentView()
}
