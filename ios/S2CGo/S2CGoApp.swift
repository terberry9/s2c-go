import SwiftUI

@main
struct S2CGoApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainMapView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    appState.handleIncomingURL(url)
                }
        }
    }
}
