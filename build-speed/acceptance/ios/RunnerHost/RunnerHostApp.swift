import SwiftUI

// Host for the UI test bundle; the tests drive the app under test by bundle id.
@main
struct RunnerHostApp: App {
    var body: some Scene {
        WindowGroup { Text("Acceptance runner") }
    }
}
