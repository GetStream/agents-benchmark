import XCTest

struct Question: Decodable {
    let id: String
    let question: String
    let must_contain: [String]?
    let must_contain_any: [String]?
}

final class ChatTests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private var redact: Bool { env["REDACT"] == "1" }

    func testQuestions() throws {
        let questions = try JSONDecoder().decode([Question].self, from: Data(env["QUESTIONS_JSON", default: "[]"].utf8))
        let conversation = env["CONVERSATION"] == "1"
        var app = launch()
        for q in questions {
            if !conversation {
                app.terminate()
                app = launch()
            }
            var problems: [String] = []
            var reply = ""
            do {
                reply = try ask(app, q.question)
                problems = failures(q, reply)
            } catch {
                problems = ["\(error)"]
            }
            print("ACCEPT ios \(q.id) \(problems.isEmpty ? "PASS" : "FAIL: " + problems.joined(separator: "; "))")
            if !redact { print("  reply: \(reply)") }
            XCTAssertTrue(problems.isEmpty, "\(q.id): \(problems)")
        }
        if conversation { sleep(2) }
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: env["APP_BUNDLE_ID", default: "com.kitebase.support"])
        app.launchEnvironment["BACKEND_URL"] = env["BACKEND_URL"]
        app.launch()
        return app
    }

    private struct UIError: Error, CustomStringConvertible {
        let description: String
    }

    private func ask(_ app: XCUIApplication, _ question: String) throws -> String {
        let input = app.descendants(matching: .any).matching(identifier: "chatInput").firstMatch
        guard input.waitForExistence(timeout: 30) else { throw UIError(description: "no element with accessibility identifier chatInput") }
        let replies = app.descendants(matching: .any).matching(identifier: "assistantMessage")
        let before = replies.count
        input.tap()
        input.typeText(question)
        let send = app.descendants(matching: .any).matching(identifier: "sendButton").firstMatch
        guard send.waitForExistence(timeout: 5) else { throw UIError(description: "no element with accessibility identifier sendButton") }
        send.tap()

        let appeared = Date().addingTimeInterval(90)
        while replies.count <= before {
            if Date() > appeared { throw UIError(description: "no new assistantMessage within 90s") }
            usleep(250_000)
        }
        let reply = replies.element(boundBy: before)
        var last = ""
        var stableSince = Date()
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            let text = self.text(of: reply)
            if text != last {
                last = text
                stableSince = Date()
            } else if !text.isEmpty && Date().timeIntervalSince(stableSince) >= 3 {
                return text
            }
            usleep(250_000)
        }
        return last
    }

    private func text(of element: XCUIElement) -> String {
        var parts = [element.label]
        if let value = element.value as? String { parts.append(value) }
        parts += element.staticTexts.allElementsBoundByIndex.map(\.label)
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalize(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2013}", with: "-").replacingOccurrences(of: "\u{2014}", with: "-")
            .replacingOccurrences(of: "\u{00a0}", with: " ").replacingOccurrences(of: "\u{202f}", with: " ")
            .lowercased()
            .replacingOccurrences(of: #"(\d+)-(minute|hour|day|week|month|year)s?\b"#, with: "$1 $2s", options: .regularExpression)
    }

    private func failures(_ q: Question, _ reply: String) -> [String] {
        let got = normalize(reply)
        let missing = (q.must_contain ?? []).filter { !got.contains(normalize($0)) }
        let any = q.must_contain_any ?? []
        var out: [String] = []
        if !missing.isEmpty { out.append(redact ? "the reply lacks an expected fact" : "reply lacks \(missing)") }
        if !any.isEmpty && !any.contains(where: { got.contains(normalize($0)) }) {
            out.append(redact ? "the reply lacks an expected fact" : "reply has none of \(any)")
        }
        return Array(Set(out))
    }
}
