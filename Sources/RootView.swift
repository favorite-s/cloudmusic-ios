import SwiftUI

struct RootView: View {
    @ObservedObject private var session = SessionStore.shared

    var body: some View {
        Group {
            if session.hasSession {
                LibraryView()
            } else {
                WelcomeView()
            }
        }
        .onAppear {
            DebugServer.shared.start()
        }
    }
}
