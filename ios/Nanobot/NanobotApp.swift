import SwiftUI

@main
struct NanobotApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.isSignedIn {
                    SessionListView()
                } else {
                    ConnectView()
                }
            }
            .environment(model)
        }
        .onChange(of: scenePhase) { _, phase in
            // iOS suspends sockets in the background; reconnect as soon as we are visible again.
            if phase == .active { model.sceneBecameActive() }
        }
    }
}
