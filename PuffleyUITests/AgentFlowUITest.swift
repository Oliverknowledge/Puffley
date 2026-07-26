import XCTest

/// Proves the Real-World Recovery Agent loop is wired end-to-end: the proactive
/// nudge's "Start my pause" launches the REAL prepared pause (a timed delay,
/// which starts the Live Activity exactly as any other delay does). `simctl` has
/// no tap primitive, so this UI test is the tap driver for that hand-off.
final class AgentFlowUITest: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testNudgeStartMyPauseLaunchesPreparedPause() {
        let app = XCUIApplication()
        app.launchArguments = ["-agentLeavingWork"]
        app.launch()

        // The agent's nudge surfaces over Today.
        let startPause = app.buttons["Start my pause"]
        XCTAssertTrue(startPause.waitForExistence(timeout: 20), "the agent nudge did not surface")
        Thread.sleep(forTimeInterval: 0.6)
        startPause.tap()

        // Accepting launches the REAL prepared pause — a pre-filled one-tap delay
        // that opens at its recommendation screen ("Start"). Its presence proves
        // the nudge → prepared-pause hand-off is wired; *beginning* the delay
        // (and its Live Activity) is the existing flow that CravingFlowUITest
        // already drives to the running "I'm done waiting" screen.
        let begin = app.buttons["Start"]
        XCTAssertTrue(begin.waitForExistence(timeout: 20),
                      "the prepared pause did not present after accepting the nudge")
        // The nudge is gone (not lingering behind the pause).
        XCTAssertFalse(app.buttons["Start my pause"].exists, "the nudge should have dismissed")
    }

    func testNudgeNotNowDismissesWithoutStartingAPause() {
        let app = XCUIApplication()
        app.launchArguments = ["-agentLeavingWork"]
        app.launch()

        let notNow = app.buttons["Not now"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 0.6)
        notNow.tap()

        // No pause is running — the delay's "I'm done waiting" must be absent.
        Thread.sleep(forTimeInterval: 1.5)
        let doneWaiting = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "done waiting")).firstMatch
        XCTAssertFalse(doneWaiting.exists, "'Not now' must not start a pause")
    }
}
