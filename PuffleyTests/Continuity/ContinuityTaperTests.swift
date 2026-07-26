import XCTest
@testable import Puffley

/// The taper: the one part of a Continuity Plan that becomes a number the app runs on.
///
/// Every other field narrows what Puffley may *say* or *offer*. This one pre-fills the
/// curve the person will actually follow, so it is held to the same grounding rule as
/// everything else — a number with no verbatim quote behind it is a number Puffley
/// invented — plus two of its own: the value must be inside the range onboarding
/// accepts, and the rate must be one `TaperPace` can express. A plan that passed here
/// but could not become a `TaperPlan` would be a plan the clinician approved and the
/// patient could never use.
final class ContinuityTaperTests: XCTestCase {

    // MARK: - Version compatibility

    /// A v1 plan predates the taper entirely. Refusing it for missing a field that did
    /// not exist when it was issued would strand every plan already in the wild.
    func testAVersionOnePlanDecodesWithNoTaper() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON())
        XCTAssertEqual(plan.schemaVersion, 1)
        XCTAssertNil(plan.taper, "a v1 plan has no taper, which is standalone behaviour")
    }

    func testAVersionTwoPlanCarriesItsTaper() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON(taper: standardTaper()))
        let taper = try XCTUnwrap(plan.taper)
        XCTAssertEqual(taper.currentPerDay.value, 15)
        XCTAssertEqual(taper.currentPerDay.source, "I am on about 15 at the moment")
        XCTAssertEqual(taper.targetPerDay?.value, 5)
        XCTAssertEqual(taper.weeklyReductionPercent, 10)
    }

    /// A v1 document may not carry a v2 field: that is a plan claiming the older
    /// contract while relying on newer meaning.
    func testAVersionOnePlanCarryingATaperIsRefused() {
        var object = planObject()
        object["schemaVersion"] = 1
        object["taper"] = taperObject()
        assertRefused(json(object))
    }

    func testAnUnknownVersionIsStillRefused() {
        var object = planObject()
        object["schemaVersion"] = 3
        assertRefused(json(object), .unsupportedVersion(found: "3"))
    }

    // MARK: - The round trip that catches a dropped field

    /// `encode(to:)` is hand-written while `CodingKeys` is synthesised, so a field can
    /// be silently dropped on the way out and the store would lose the taper on every
    /// read-back. This is the test that catches that.
    func testATaperSurvivesEncodingAndDecoding() throws {
        let original = try ContinuityPlanDecoder.decode(planJSON(taper: standardTaper()))
        let reencoded = try JSONEncoder().encode(original)
        let round = try ContinuityPlanDecoder.decode(reencoded)
        XCTAssertEqual(round.taper, original.taper)
        XCTAssertEqual(round.schemaVersion, 2)
    }

    func testATaperSurvivesTheCompactQRForm() throws {
        let compact: [String: Any] = [
            "i": "plan-test-1",
            "t": ContinuityPlanDates.dateTimeString(Date().addingTimeInterval(-86_400)),
            "c": "Dr Chen",
            "n": "Sam",
            "g": ["x": "Cut down to five a day", "s": "Let's aim for about five a day."],
            "tr": [], "ai": [], "pt": [], "er": [],
            "cf": ["o": "high"],
            "tp": ["c": ["v": 15, "s": "I am on about 15 at the moment"],
                   "g": ["v": 5, "s": "get down to under five a day"],
                   "p": 10],
        ]
        let expanded = try ContinuityPlanWire.schemaJSON(from: json(compact))
        let plan = try ContinuityPlanDecoder.decode(expanded)
        XCTAssertEqual(plan.schemaVersion, 2, "carrying a taper makes it a v2 document")
        XCTAssertEqual(plan.taper?.currentPerDay.value, 15)
        XCTAssertEqual(plan.taper?.weeklyReductionPercent, 10)
    }

    /// A compact plan with no taper must still expand as v1 — otherwise every QR made
    /// before this feature would be relabelled and judged against a contract it was
    /// never written to.
    func testACompactPlanWithoutATaperStaysVersionOne() throws {
        let compact: [String: Any] = [
            "i": "plan-test-1",
            "t": ContinuityPlanDates.dateTimeString(Date().addingTimeInterval(-86_400)),
            "c": "Dr Chen",
            "n": "Sam",
            "g": ["x": "Cut down to five a day", "s": "Let's aim for about five a day."],
            "tr": [], "ai": [], "pt": [], "er": [],
            "cf": ["o": "high"],
        ]
        let expanded = try ContinuityPlanWire.schemaJSON(from: json(compact))
        let plan = try ContinuityPlanDecoder.decode(expanded)
        XCTAssertEqual(plan.schemaVersion, 1)
        XCTAssertNil(plan.taper)
    }

    // MARK: - Grounding: a number needs the words that produced it

    func testANumberWithNoQuoteIsRefused() {
        assertRefused(planJSON(taper: ["currentPerDay": ["value": 15, "source": ""]]))
    }

    func testANumberWithAWhitespaceOnlyQuoteIsRefused() {
        assertRefused(planJSON(taper: ["currentPerDay": ["value": 15, "source": "   "]]))
    }

    func testATargetWithNoQuoteIsRefused() {
        assertRefused(planJSON(taper: [
            "currentPerDay": ["value": 15, "source": "I am on about 15 at the moment"],
            "targetPerDay": ["value": 5, "source": ""],
        ]))
    }

    /// The anchor is what the whole curve is computed from, so a taper without one is
    /// not a partial taper — it is not a taper.
    func testATaperWithNoCurrentPerDayIsRefused() {
        assertRefused(planJSON(taper: ["targetPerDay": ["value": 5, "source": "under five a day"]]))
    }

    // MARK: - Values the app could not run

    func testACountBelowTheRangeIsRefused() {
        assertRefused(planJSON(taper: ["currentPerDay": ["value": 0, "source": "none at all"]]))
    }

    func testACountAboveTheRangeIsRefused() {
        assertRefused(planJSON(taper: ["currentPerDay": ["value": 501, "source": "about 501 a day"]]))
    }

    /// The rate must be one `TaperPace` can express. Anything else describes a taper
    /// the app is unable to run, which would be a plan the patient could never follow.
    func testARateOutsideTheAllowedSetIsRefused() {
        for rate in [0, 7, 20, 100] {
            assertRefused(planJSON(taper: [
                "currentPerDay": ["value": 15, "source": "I am on about 15 at the moment"],
                "weeklyReductionPercent": rate,
            ]), nil, "a \(rate)% weekly rate should be refused")
        }
    }

    func testTheThreeAllowedRatesAreAccepted() throws {
        for rate in [5, 10, 15] {
            let plan = try ContinuityPlanDecoder.decode(planJSON(taper: [
                "currentPerDay": ["value": 15, "source": "I am on about 15 at the moment"],
                "weeklyReductionPercent": rate,
            ]))
            XCTAssertEqual(plan.taper?.weeklyReductionPercent, rate)
        }
    }

    /// The rate is optional: a clinician who did not set one leaves onboarding's own
    /// default in place rather than blocking the plan.
    func testATaperWithNoRateIsAccepted() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON(taper: [
            "currentPerDay": ["value": 15, "source": "I am on about 15 at the moment"],
        ]))
        XCTAssertNil(plan.taper?.weeklyReductionPercent)
        XCTAssertEqual(plan.taper?.currentPerDay.value, 15)
    }

    /// The range matches what onboarding accepts, so a plan can never carry a number
    /// `BaselineRules` would reject.
    func testTheAllowedRangeMatchesOnboarding() {
        XCTAssertEqual(ContinuityPlan.Taper.dailyCountRange, BaselineRules.range)
    }


    /// The demo fixture must decode — `-importPlanFixture` is how every screenshot and
    /// demo run gets a plan, and a fixture that silently fails to import makes the whole
    /// pre-fill path look broken when it is not.
    func testTheDemoFixtureDecodesWithItsTaper() throws {
        let plan = try ContinuityPlanDecoder.decode(ContinuityPlanFixture.json())
        XCTAssertEqual(plan.schemaVersion, 2)
        XCTAssertEqual(plan.taper?.currentPerDay.value, 15)
        XCTAssertEqual(plan.taper?.weeklyReductionPercent, 10)
    }

    // MARK: - Helpers


    private func standardTaper() -> [String: Any] { taperObject() }

    private func taperObject() -> [String: Any] {
        [
            "currentPerDay": ["value": 15, "source": "I am on about 15 at the moment"],
            "targetPerDay": ["value": 5, "source": "get down to under five a day"],
            "weeklyReductionPercent": 10,
        ]
    }

    private func planObject() -> [String: Any] {
        [
            "schemaVersion": 1,
            "planId": "plan-test-1",
            "issuedAt": ContinuityPlanDates.dateTimeString(Date().addingTimeInterval(-86_400)),
            "clinician": ["displayName": "Dr Chen"],
            "patientFirstName": "Sam",
            "goal": ["text": "Cut down to five a day", "source": "Let's aim for about five a day."],
            "triggers": [], "allowedInterventions": [], "prohibitedTopics": [], "escalationRules": [],
            "reviewDate": ContinuityPlanDates.dayString(Date().addingTimeInterval(28 * 86_400)),
            "patientSummary": "Five a day for now.",
            "confidence": ["overall": "high"],
        ]
    }

    /// A v2 plan carrying `taper`; without one, the v1 object unchanged.
    private func planJSON(taper: [String: Any]? = nil) -> Data {
        var object = planObject()
        if let taper {
            object["schemaVersion"] = 2
            object["taper"] = taper
        }
        return json(object)
    }

    private func json(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    private func assertRefused(_ data: Data, _ expected: ContinuityPlanError? = nil,
                               _ message: String = "",
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ContinuityPlanDecoder.decode(data), message, file: file, line: line) { error in
            guard let error = error as? ContinuityPlanError else {
                return XCTFail("not a ContinuityPlanError: \(error)", file: file, line: line)
            }
            if let expected { XCTAssertEqual(error, expected, file: file, line: line) }
        }
    }
}
