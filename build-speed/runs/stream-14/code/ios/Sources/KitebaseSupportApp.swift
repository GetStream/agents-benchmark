import SwiftUI

@main
struct KitebaseSupportApp: App {
    init() {
        configureKitebaseAppearance()
    }

    var body: some Scene {
        WindowGroup {
            SupportRootView()
        }
    }
}
