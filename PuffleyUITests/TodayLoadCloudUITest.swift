import XCTest

/// Drives the real Today screen with real `+5` taps so the load cloud's ramp
/// can be seen growing against a live count (the simulator has no tap
/// primitive; this UI test is the tap driver — same pattern as
/// `CravingFlowUITest`).
///
/// Attaches a screenshot after each batch, so the run's result bundle contains
/// the whole ramp in order. The assertions are deliberately weak — the cloud is
/// `.accessibilityHidden(true)` and therefore invisible to XCUITest by design,
/// so what this test can prove is that the screen survives the taps; the ramp
/// itself is verified by eye from the attachments and by `LoadMascotTests`.
final class TodayLoadCloudUITest: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testCloudGrowsAsTheDayFills() {
        let app = XCUIApplication()
        app.launch()

        pause(2.5)
        attach(app, named: "load-00-start")

        // Six batches of +5. Whatever the seeded target is, this walks the
        // count from wherever it starts up through and past the limit, so the
        // ramp passes every stage boundary it can reach.
        for batch in 1...6 {
            tap(containing: "+5")
            pause(1.2)   // let the ~400ms cross-fade settle
            attach(app, named: String(format: "load-%02d-after-%d-taps", batch, batch * 5))
        }

        // The screen is still alive and still logging after the whole ramp.
        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "+5")).firstMatch.exists,
            "Today's log controls must survive the full ramp")
    }


    // TEMPORARY: grant notifications by tapping the system alert, which only XCUITest
    // can reach. simctl has no tap primitive and `simctl privacy grant notifications`
    // is rejected by the simulator.
    func testGrantNotificationPermission() {
        let app = XCUIApplication()
        app.launchArguments = ["-seedLeavingWorkDemo"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 15) {
            allow.tap()
            pause(1.5)
        }
        attach(app, named: "granted")
        XCTAssertFalse(allow.exists, "the permission alert should be gone")
    }

    // MARK: - Helpers

    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    /// Screenshots the whole screen rather than the app element. Asking the
    /// *app* for a screenshot fails outright ("cannot request screenshot data
    /// because it does not exist") if the automation session blips between the
    /// tap and the capture — which is a flake in the harness, not a defect in
    /// the screen. The screen-level capture has no such dependency.
    private func attach(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(containing substring: String, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let app = XCUIApplication()
        let button = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", substring)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout),
                      "no button containing '\(substring)'", file: file, line: line)
        pause(0.4)
        button.tap()
    }
}
