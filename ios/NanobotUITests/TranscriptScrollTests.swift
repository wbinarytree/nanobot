import XCTest

/// Rows that open and close stay where the reader tapped them, against the demo gateway.
final class TranscriptScrollTests: XCTestCase {
    private var app: XCUIApplication!
    private var composer: XCUIElement { app.descendants(matching: .any)["composer"] }

    @MainActor
    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = ["NANOBOT_DEMO": "1"]
        app.launch()
        XCTAssertTrue(app.buttons["Topic actions for Morning briefing"].waitForExistence(timeout: 10))
    }

    /// A short topic starts at the top, so its thought opens downward.
    @MainActor
    func testAThoughtOpensInPlaceInAShortTopic() {
        app.buttons["New topic"].tap()
        send("Summarize what changed in the gateway this week and anything that still looks risky")
        assertStaysInPlace(app.buttons["Thought"])
    }

    /// A topic left with the keyboard up after a turn opens again at its end, where the scroll view
    /// keeps the end in place: rows opened there must still grow downward.
    @MainActor
    func testRowsOpenInPlaceAtTheEndOfATopic() {
        app.staticTexts["Speed up the WebUI test suite"].tap()
        send("Is it safe to merge")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["Speed up the WebUI test suite"].tap()
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        sleep(2)
        let answer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'This is the demo gateway'")).firstMatch
        XCTAssertLessThan(answer.frame.maxY, composer.frame.minY, "opens at the end, above the composer")
        assertStaysInPlace(last(app.buttons.matching(identifier: "Thought")))
        assertStaysInPlace(last(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Ran, ls'"))))
    }

    /// Scrolled back, a folded tool trace opens in place, and the jump button returns to the end.
    @MainActor
    func testAFoldedTraceOpensInPlaceAndJumpReturnsToTheEnd() {
        app.staticTexts["Speed up the WebUI test suite"].tap()
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        sleep(1)
        let from = app.scrollViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 160)), withVelocity: .slow, thenHoldForDuration: 0.4)
        assertStaysInPlace(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ran 3 commands'")).firstMatch)

        let jump = app.buttons["Jump to latest"]
        jump.tap()
        XCTAssertTrue(jump.waitForNonExistence(timeout: 3))
        let end = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Most of what'")).firstMatch
        XCTAssertLessThan(end.frame.maxY, composer.frame.minY, "the end shows above the composer")
    }

    @MainActor
    private func send(_ text: String) {
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        composer.typeText(text)
        app.buttons["Send"].tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Stop"].waitForNonExistence(timeout: 30), "the turn ends")
    }

    private func last(_ query: XCUIElementQuery) -> XCUIElement {
        query.element(boundBy: query.count - 1)
    }

    @MainActor
    private func assertStaysInPlace(_ row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(row.waitForExistence(timeout: 3), file: file, line: line)
        let top = row.frame.minY
        row.tap()
        sleep(1)
        XCTAssertEqual(row.frame.minY, top, accuracy: 1, "opened", file: file, line: line)
        row.tap()
        sleep(1)
        XCTAssertEqual(row.frame.minY, top, accuracy: 1, "closed", file: file, line: line)
    }
}
