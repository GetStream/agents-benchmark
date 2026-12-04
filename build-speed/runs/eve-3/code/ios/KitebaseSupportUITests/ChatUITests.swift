import XCTest

final class ChatUITests: XCTestCase {
    func testAsksAQuestion() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BACKEND_URL"] = ProcessInfo.processInfo.environment["TEST_BACKEND_URL"] ?? "http://localhost:21234"
        app.launch()
        let input = app.textFields["chatInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("Has order ORD-1002 shipped?")
        app.buttons["sendButton"].tap()
        let reply = app.staticTexts["assistantMessage"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 120))
        print("REPLY: \(reply.label)")
        XCTAssertTrue(reply.label.lowercased().contains("in_transit") || reply.label.lowercased().contains("in transit"))
    }
}
