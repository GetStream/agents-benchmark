import XCTest

final class ChatFlowUITests: XCTestCase {
    func testAskQuestion() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BACKEND_URL"] = ProcessInfo.processInfo.environment["TEST_BACKEND_URL"] ?? "http://localhost:8080"
        app.launch()

        let input = app.textFields["chatInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("How long is the free trial?")
        app.buttons["sendButton"].tap()

        let reply = app.staticTexts["assistantMessage"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 120))
        print("REPLY: \(reply.label)")
    }
}
