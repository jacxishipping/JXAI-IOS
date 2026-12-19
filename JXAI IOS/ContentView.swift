import SwiftUI

@MainActor
struct ContentView: View {
    @State private var appState = AppState()

    var body: some View {
        ChatView(appState: appState)
            .task {
                await appState.restore()
            }
    }
}

#Preview {
    ContentView()
}
