import SwiftUI

@main
struct KitebaseSupportApp: App {
    var body: some Scene {
        WindowGroup {
            ChatView()
                .preferredColorScheme(.light)
        }
    }
}
