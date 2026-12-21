import SwiftUI

@main
struct KitebaseSupportApp: App {
    @StateObject private var store = SupportChatStore()

    init() {
        KitebaseTheme.configureStreamAppearance()
    }

    var body: some Scene {
        WindowGroup {
            ChatScreen(store: store)
        }
    }
}
