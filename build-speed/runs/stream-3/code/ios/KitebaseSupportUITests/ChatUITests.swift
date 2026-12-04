import XCTest

final class ChatUITests: XCTestCase {
    func testAsksAndShowsReply() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BACKEND_URL"] =
            ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        app.launch()

        let input = app.textFields["chatInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("Has order ORD-1001 arrived?")
        app.buttons["sendButton"].tap()

        let reply = app.staticTexts["assistantMessage"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 120))
        XCTAssertTrue(reply.label.lowercased().contains("delivered"), reply.label)
    }
}
