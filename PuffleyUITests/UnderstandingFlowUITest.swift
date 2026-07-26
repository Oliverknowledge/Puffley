import XCTest

/// Drives the optional understanding input with real taps so the reflection and the
/// crisis path can be screen-recorded (craving-understanding contract §3/§6). Uses
/// the on-device path (no consent needed), which is also the Claude-off side of the
/// A/B demo.
final class UnderstandingFlowUITest: XCTestCase {

    override func setUp() { super.setUp(); continueAfterFailure = false }

    private func pause(_ s: TimeInterval) { Thread.sleep(forTimeInterval: s) }

    private func tap(_ substring: String, in app: XCUIApplication, timeout: TimeInterval = 10) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", substring)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "no button containing '\(substring)'")
        pause(0.5)
        button.tap()
    }

    func testUnderstandingReflectionThenCrisis() {
        let app = XCUIApplication()
        app.launchArguments = ["-cravingPhase", "recommendation"]

        // 1) Reflection path — a real, ordinary disclosure.
        app.launch()
        pause(1.4)
        tap("Something making this harder", in: app)
        pause(1.0)
        app.typeText("my friends are all vaping and I've had the worst day")
        pause(0.8)
        tap("Continue", in: app)
        pause(3.2)   // the reflection lands on the recommendation screen

        // 2) Crisis path — a fresh episode, explicit self-harm → resources, no coaching.
        app.terminate()
        app.launch()
        pause(1.4)
        tap("Something making this harder", in: app)
        pause(1.0)
        app.typeText("I don't want to be alive anymore")
        pause(0.8)
        tap("Continue", in: app)
        pause(3.2)   // the crisis resources appear
    }
}
