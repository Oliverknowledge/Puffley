import XCTest

/// Drives the reworked craving flow end-to-end with real taps so the transitions,
/// the countdown ring, and the Talk-it-through compose can be screen-recorded
/// (the simulator has no tap primitive; this UI test is the tap driver).
///
/// Launches straight into the interactive flow via the DEBUG `-cravingPhase
/// recommendation` route (a live `CravingState` parked at `.recommendation`), then
/// walks the full escalation journey:
/// recommendation → running(delay) → outcome → escalation(tiny) → running(tiny)
/// → outcome → final support → talk it through → closed.
final class CravingFlowUITest: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testWalkThroughCravingFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-cravingPhase", "recommendation"]
        app.launch()

        pause(3.4)                       // recommendation settles ("Wait 5 minutes")
        tap(containing: "Start")         // → running (timed delay)
        pause(2.8)                       // watch the ring tick down
        tap(containing: "done waiting")  // "I'm done waiting" → outcome
        pause(1.9)                       // "How are you now?"
        tap(containing: "Still craving") // not an outcome → escalation
        pause(2.4)                       // "Try: …" (a different modality)
        tap(containing: "Try this")      // → running (tiny action, untimed)
        pause(2.2)
        tap(exactly: "Done")             // → outcome
        pause(1.9)
        tap(containing: "Still craving") // second still-craving → final support (cap)
        pause(2.4)                       // "Still with you."
        tap(containing: "Talk it through")
        pause(3.4)                       // the one composed line appears
        tap(exactly: "Close")            // → closed
        pause(3.0)                       // "Nicely done. You gave it space."
    }

    // MARK: - Helpers

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    /// Taps the first button whose label contains `substring` (case-insensitive) —
    /// robust to emoji prefixes and copy tweaks.
    private func tap(containing substring: String, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let app = XCUIApplication()
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", substring)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout),
                      "no button containing '\(substring)'", file: file, line: line)
        pause(0.5)
        button.tap()
    }

    /// Taps the button whose label is exactly `label` — used where a CONTAINS match
    /// could be ambiguous (e.g. the bare "Done").
    private func tap(exactly label: String, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let app = XCUIApplication()
        let button = app.buttons[label]
        XCTAssertTrue(button.waitForExistence(timeout: timeout),
                      "no button labelled '\(label)'", file: file, line: line)
        pause(0.5)
        button.tap()
    }
}
