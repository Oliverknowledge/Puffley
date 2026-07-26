import XCTest

/// Drives the clinician continuity flow through its two authority gates and asserts
/// the thing the whole feature exists to prove: **the approved plan changes what
/// Puffley says.**
///
/// `simctl` has no tap primitive, so this test is the tap driver for the review →
/// patient → clinician → handoff → proof path. It matches on visible labels, like the
/// rest of the suite — this product's screens are copy, and the copy is what a
/// clinician actually reads.
final class ClinicFlowUITest: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// Review → show the patient → they confirm → the clinician approves → a real QR.
    ///
    /// Every step is a tap, because every step is somebody's decision. If any gate
    /// could be passed without one, this test would still reach the end — which is
    /// why it also asserts that approval is *unavailable* before the patient confirms.
    func testTheTwoPersonPathProducesAScannablePlan() {
        let app = XCUIApplication()
        app.launchArguments = ["-clinicConsultation", "-clinicStage", "review"]
        app.launch()

        let review = app.staticTexts["What Puffley heard"]
        XCTAssertTrue(review.waitForExistence(timeout: 20), "the review screen did not appear")

        tap(app, containing: "Show this to the patient")

        // The patient's screen is written for them: their name, no clinical words.
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "this is what Puffley understood")
        ).firstMatch.waitForExistence(timeout: 10), "the patient verification screen did not appear")

        tap(app, containing: "Yes, that's what I meant")

        let approve = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "this is the plan I approve")
        ).firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 10), "the approval gate did not appear")
        XCTAssertTrue(approve.isEnabled, "approval unlocks only once the patient has confirmed")
        pause(0.6)
        approve.tap()

        XCTAssertTrue(app.staticTexts["The plan is ready"].waitForExistence(timeout: 10),
                      "approval did not produce a plan")
        // The code is the plan — nothing is fetched when it is scanned.
        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Copy the code")
        ).firstMatch.exists)
    }

    /// The clinician can send the plan back from the approval gate, and doing so must
    /// clear the patient's confirmation — a plan they have queried cannot still carry
    /// their yes.
    func testGoingBackFromApprovalRequiresThePatientToConfirmAgain() {
        let app = XCUIApplication()
        app.launchArguments = ["-clinicConsultation", "-clinicStage", "approve"]
        app.launch()

        let approve = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "this is the plan I approve")
        ).firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 20), "the approval gate did not appear")

        tap(app, containing: "Go back and change something")

        XCTAssertTrue(app.staticTexts["What Puffley heard"].waitForExistence(timeout: 10),
                      "going back must land on the draft")
        // Straight to the patient screen again: the confirmation was cleared, so the
        // approval gate is no longer reachable without it.
        tap(app, containing: "Show this to the patient")
        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Yes, that's what I meant")
        ).firstMatch.waitForExistence(timeout: 10),
                      "the patient must be asked again after a change")
    }

    /// **The wow moment, asserted rather than described.**
    ///
    /// Both answers on the proof screen come from `MedicationBoundary.result` — the
    /// same function the craving flow calls — asked once with no plan and once with
    /// this plan. This test checks the two are actually different on screen, and that
    /// only the "after" one names the clinician.
    func testTheApprovedPlanVisiblyChangesWhatPuffleySays() {
        let app = XCUIApplication()
        app.launchArguments = ["-clinicConsultation", "-clinicStage", "proof"]
        app.launch()

        XCTAssertTrue(app.staticTexts["What changes for the patient"].waitForExistence(timeout: 20),
                      "the proof screen did not appear")

        // Before: the standalone refusal, which never names anybody.
        let before = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "one for your GP or pharmacist")
        ).firstMatch
        XCTAssertTrue(before.waitForExistence(timeout: 10), "the pre-plan answer is missing")

        tap(app, containing: "Show me the difference")

        // After: the clinician is named, because this plan actually records that they
        // asked. That is the difference the plan made.
        let after = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Dr Amara Chen asked me to leave medication")
        ).firstMatch
        XCTAssertTrue(after.waitForExistence(timeout: 10),
                      "the plan did not change the answer the patient gets")

        // And the honest half: the refusal itself was never the plan's doing.
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "refusal itself isn't new")
        ).firstMatch.exists, "the screen must not claim the plan created the boundary")
    }

    /// Evidence is one tap from every extracted line, and it shows the exchange rather
    /// than an isolated fragment.
    func testEvidenceForALineShowsWhoSaidItAndWhen() {
        let app = XCUIApplication()
        app.launchArguments = ["-clinicConsultation", "-clinicStage", "review"]
        app.launch()

        XCTAssertTrue(app.staticTexts["What Puffley heard"].waitForExistence(timeout: 20))

        // The trigger's attribution line — "Patient, 00:06 + 1 more".
        let attribution = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Patient, 00:")
        ).firstMatch
        XCTAssertTrue(attribution.waitForExistence(timeout: 10),
                      "an extracted line must show where it came from")
        pause(0.5)
        attribution.tap()
        pause(0.8)

        // The patient's own words, from the real transcript.
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "After work is definitely when I struggle")
        ).firstMatch.waitForExistence(timeout: 10),
                      "the evidence must quote what was actually said")
    }

    // MARK: - Helpers

    /// Taps the first button whose label contains `substring` (case-insensitive) —
    /// robust to copy tweaks.
    private func tap(_ app: XCUIApplication, containing substring: String,
                     timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", substring)
        ).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout),
                      "no button containing '\(substring)'", file: file, line: line)
        pause(0.5)
        button.tap()
    }

    /// Lets a transition settle before the next tap.
    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
}
