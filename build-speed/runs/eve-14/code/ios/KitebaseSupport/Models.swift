import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
        case error(retryPrompt: String)
    }

    let id: UUID
    let role: Role
    let content: String

    init(id: UUID = UUID(), role: Role, content: String) {
        self.id = id
        self.role = role
        self.content = content
    }
}

struct StarterPrompt: Identifiable {
    let id = UUID()
    let category: String
    let prompt: String
}

let kitebaseStarterPrompts: [StarterPrompt] = [
    StarterPrompt(
        category: "PLANS & BILLING",
        prompt: "Compare Kitebase Free, Team, and Business plans"
    ),
    StarterPrompt(
        category: "KITEBASE SCRIBE",
        prompt: "What comes in the box with the Kitebase Scribe?"
    ),
    StarterPrompt(
        category: "ORDER TRACKING",
        prompt: "How do I track my Scribe order?"
    ),
]
