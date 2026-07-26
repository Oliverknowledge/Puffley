import XCTest

/// Drives the app through the demo reel's beats with real taps, slowly enough to be
/// filmed.
///
/// This exists because `simctl` has no tap primitive: a screen recording of the app
/// sitting still is a slideshow, and the thing worth showing here is the *carry* — a
/// clinician's sentence arriving intact at the moment somebody reaches for their vape.
/// That only reads as real if the taps are real.
///
/// It is a recording harness, not a test of behaviour. The assertions are weak on
/// purpose: they check that each beat's screen actually arrived, so a reel is never
/// filmed against a broken or empty state, and otherwise get out of the way. Anything
/// worth asserting about these screens is asserted in the suites that own them.
///
/// Pacing is deliberate. `beat` holds long enough for a viewer to read the line that
/// matters before the next tap, because the reel is watched once, at speed, by someone
/// deciding whether to keep watching.
final class DemoReelUITest: XCTestCase {

    /// How long a finished screen sits before the next action.
    private let beat: TimeInterval = 1.9

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// Beat 1 — Today, and the cloud filling as the day is logged.
    func testReelTodayAndCloud() {
        let app = launch(["-seedDemoData"])
        hold(2.2)

        // Three batches of +5: enough for the cloud to visibly gain weight without
        // labouring the point. The cross-fade is ~400ms, so 1.2s lets each stage land.
        for _ in 1...3 {
            tap(app, containing: "+5")
            hold(1.2)
        }
        hold(beat)

        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "puffs left")).firstMatch.exists,
            "Today must still be showing its count after the ramp")
    }

    /// Beat 2 — what the clinician's consultation became, quote by quote.
    func testReelConsultationReview() {
        let app = launch(["-clinicConsultation", "-clinicStage", "review"])
        hold(2.6)

        // Scroll the grounded items past the camera. Small increments: a full-page
        // jump skips the quotes, which are the whole argument of this screen.
        for _ in 1...3 {
            app.swipeUp(velocity: .slow)
            hold(1.5)
        }
        hold(beat)

        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "patient")).firstMatch.exists,
            "The review screen must offer the hand-to-patient step")
    }

    /// Beat 3 — the payoff: the plan is live, and a craving carries the clinician's
    /// own words into the moment.
    func testReelCravingCarriesThePlan() {
        // The plan has to be ACTIVE first or the craving screen carries no
        // attribution and the reel's closing line simply is not on screen.
        let primed = launch(["-clinicConsultation", "-clinicStage", "active"])
        hold(2.4)
        primed.terminate()

        let app = launch(["-actionCraving"])
        hold(3.4)   // the attribution line is the shot; let it be read

        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "asked Puffley")).firstMatch.exists,
            "The craving screen must name the clinician who asked for this")
        hold(beat)
    }

    // MARK: - Helpers

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func hold(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    private func tap(_ app: XCUIApplication, containing text: String) {
        let button = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        guard button.waitForExistence(timeout: 6) else {
            return XCTFail("No button containing '\(text)' — the reel would film a dead screen")
        }
        button.tap()
    }
}
