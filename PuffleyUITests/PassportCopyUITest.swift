import XCTest

/// Temporary: proves the passport framing renders in Settings.
final class PassportCopyUITest: XCTestCase {
    func testPassportCopyIsOnScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-showSettings"]
        app.launch()

        let heading = app.staticTexts["Your recovery passport"]
        let button = app.buttons["Share my passport"]

        for _ in 0..<12 {
            if heading.exists && button.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(heading.exists, "passport heading missing")
        XCTAssertTrue(button.exists, "passport button missing")
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "change clinic")).firstMatch.exists,
            "portability line missing")
        let s = XCUIScreen.main.screenshot()
        try? s.pngRepresentation.write(to: URL(fileURLWithPath:
            "/private/tmp/claude-501/-Users-oliver-stevenson-Documents-puffley/4e367d54-1a05-41a0-82d0-097abbed0ea1/scratchpad/passport-section.png"))
    }
}
