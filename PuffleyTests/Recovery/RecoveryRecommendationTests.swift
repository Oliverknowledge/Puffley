import XCTest
@testable import Puffley

/// §2 — the craving recommendation: evidence-before-adaptive gating, pass-rate
/// ranking with the deterministic tie-break, in-context filtering, capped
/// escalation to a different modality, and purity. Fully deterministic: a fixed
/// UTC calendar and a fixed `now` (bucket 6 = "12–2 PM" at the 2-hour default).
final class RecoveryRecommendationTests: XCTestCase {

    private let cal = RecoveryFixtures.utc
    /// `now` at hour 12 → bucket 6 → label "12–2 PM" at `bucketHours == 2`.
    private var now: Date { RecoveryFixtures.now(day: 30, hour: 12) }
    private let contextLabel = "12–2 PM"

    /// A resolved craving carrying `usedKind`, placed by wall-clock `hour` so the
    /// bucketing (hour 12/13 = in-context, hour 8 = out) is exact.
    private func used(_ kind: InterventionKind, _ outcome: CravingOutcome,
                      hour: Int = 12, day: Int = 0) -> Craving {
        let d = RecoveryFixtures.date(day: day, hour: hour)
        return Craving(timestamp: d, delayMinutes: 5, startedAt: d, endedAt: nil,
                       outcome: outcome, wasPrepared: false,
                       recommendedKind: nil, usedKind: kind, didEscalate: false)
    }

    /// `n` in-context cravings of `kind`, `passed` of them `.resisted`.
    private func many(_ kind: InterventionKind, used n: Int, passed: Int, hour: Int = 12) -> [Craving] {
        (0..<n).map { i in used(kind, i < passed ? .resisted : .gaveIn, hour: hour, day: i) }
    }

    private func recommend(_ cravings: [Craving], tinyActions: [TinyAction] = [],
                           step: Int = 0) -> InterventionRecommendation {
        RecoveryEngine.recommendation(cravings: cravings, tinyActions: tinyActions,
                                      escalationStep: step, now: now, calendar: cal)
    }

    // MARK: - Thin data → safe default

    func testThinDataDefaultsToDelayFiveAtStepZero() {
        let r = recommend([])
        XCTAssertEqual(r.kind, .delay(minutes: 5))
        XCTAssertEqual(r.confidence, .defaulting)
        XCTAssertEqual(r.evidence.windowLabel, contextLabel)
        XCTAssertEqual(r.evidence.usedCount, 0)
        XCTAssertEqual(r.evidence.passedCount, 0)
    }

    func testBelowSampleFloorStaysDefaultingWithThinCounts() {
        // Four delay:5 uses (< 5) → still defaulting; evidence reflects delay:5.
        let r = recommend(many(.delay(minutes: 5), used: 4, passed: 4))
        XCTAssertEqual(r.kind, .delay(minutes: 5))
        XCTAssertEqual(r.confidence, .defaulting)
        XCTAssertEqual(r.evidence.usedCount, 4)
        XCTAssertEqual(r.evidence.passedCount, 4)
    }

    // MARK: - Emerging (threshold met, no dominant winner)

    func testEmergingPicksBestByPassRate() {
        // hold 5/5 (1.0) beats walk 3/3-fail (0.0); runner-up under the floor → emerging.
        let cravings = many(.hold, used: 5, passed: 5)
            + many(.tinyAction(id: "walk"), used: 3, passed: 0)
        let r = recommend(cravings)
        XCTAssertEqual(r.kind, .hold)
        XCTAssertEqual(r.confidence, .emerging)
        XCTAssertEqual(r.evidence.usedCount, 5)
        XCTAssertEqual(r.evidence.passedCount, 5)
        XCTAssertEqual(r.evidence.windowLabel, contextLabel)
    }

    func testEmergingWhenMarginTooSmallDespiteBothAtFloor() {
        // hold 8/10 (0.8) vs delay:5 7/10 (0.7): both ≥ 5 uses but margin 0.1 < 0.2.
        let cravings = many(.hold, used: 10, passed: 8)
            + many(.delay(minutes: 5), used: 10, passed: 7)
        let r = recommend(cravings)
        XCTAssertEqual(r.kind, .hold)
        XCTAssertEqual(r.confidence, .emerging)
    }

    func testEmergingWhenWinnerBelowSampleFloor() {
        // Total in-context = 6 (≥ 5) so not defaulting, but the winner hold has
        // only 3 uses → cannot be established.
        let cravings = many(.hold, used: 3, passed: 3)
            + many(.tinyAction(id: "walk"), used: 3, passed: 0)
        let r = recommend(cravings)
        XCTAssertEqual(r.kind, .hold)
        XCTAssertEqual(r.confidence, .emerging)
    }

    // MARK: - Established (margin + sample floor)

    func testEstablishedWhenMarginAndFloorsMet() {
        // hold 5/5 (1.0) vs delay:5 2/5 (0.4): margin 0.6 ≥ 0.2, both ≥ 5.
        let cravings = many(.hold, used: 5, passed: 5)
            + many(.delay(minutes: 5), used: 5, passed: 2)
        let r = recommend(cravings)
        XCTAssertEqual(r.kind, .hold)
        XCTAssertEqual(r.confidence, .established)
        XCTAssertEqual(r.evidence.passedCount, 5)
        XCTAssertEqual(r.evidence.usedCount, 5)
    }

    func testEmergingWhenMarginJustUnderThreshold() {
        // hold 5/6 (0.833) vs delay:5 4/6 (0.667): margin ≈ 0.167 < 0.2 → emerging,
        // even though both clear the sample floor.
        let cravings = many(.hold, used: 6, passed: 5)
            + many(.delay(minutes: 5), used: 6, passed: 4)
        XCTAssertEqual(recommend(cravings).confidence, .emerging)
    }

    func testNotEstablishedWhenRunnerUpUnderFloor() {
        // Same strong margin, but runner-up has only 4 uses → emerging, not established.
        let cravings = many(.hold, used: 5, passed: 5)
            + many(.delay(minutes: 5), used: 4, passed: 1)
        let r = recommend(cravings)
        XCTAssertEqual(r.kind, .hold)
        XCTAssertEqual(r.confidence, .emerging)
    }

    // MARK: - Deterministic tie-break

    func testTieBreakPrimaryBeforeSecondary() {
        // Equal pass rate 0.6: primary hold beats secondary walk.
        let cravings = many(.hold, used: 5, passed: 3)
            + many(.tinyAction(id: "walk"), used: 5, passed: 3)
        XCTAssertEqual(recommend(cravings).kind, .hold)
    }

    func testTieBreakLexicographicCodeAmongPrimaries() {
        // Equal rate, both primary: lower code wins. "delay:5" < "hold".
        let a = many(.delay(minutes: 5), used: 5, passed: 3)
            + many(.hold, used: 5, passed: 3)
        XCTAssertEqual(recommend(a).kind, .delay(minutes: 5))
        // "delay:10" < "delay:5" ('1' < '5'), so delay:10 wins over delay:5.
        let b = many(.delay(minutes: 10), used: 5, passed: 3)
            + many(.delay(minutes: 5), used: 5, passed: 3)
        XCTAssertEqual(recommend(b).kind, .delay(minutes: 10))
    }

    // MARK: - In-context filtering

    func testOutOfContextCravingsAreIgnored() {
        // In-context: hold 5/5 only. Out-of-context (hour 8, bucket 4): a pile of
        // delay:5 that would dominate if counted. Recommendation must ignore them.
        let cravings = many(.hold, used: 5, passed: 5, hour: 12)
            + many(.delay(minutes: 5), used: 20, passed: 20, hour: 8)
        let r = recommend(cravings)
        XCTAssertEqual(r.kind, .hold)
        XCTAssertEqual(r.evidence.usedCount, 5, "only the 5 in-context hold uses count")
    }

    func testUnresolvedCravingsAreIgnored() {
        // outcome == nil are not in-context evidence → thin data → defaulting.
        let open = (0..<8).map { i in
            Craving(timestamp: RecoveryFixtures.date(day: i, hour: 12), delayMinutes: 5,
                    startedAt: RecoveryFixtures.date(day: i, hour: 12), endedAt: nil,
                    outcome: nil, wasPrepared: false, recommendedKind: nil,
                    usedKind: .hold, didEscalate: false)
        }
        let r = recommend(open)
        XCTAssertEqual(r.kind, .delay(minutes: 5))
        XCTAssertEqual(r.confidence, .defaulting)
    }

    // MARK: - Escalation (step 1 → different modality)

    func testStepOneAfterPrimaryPicksFirstTinyAction() {
        // Thin data → step 0 is .delay(5) (a primary). Step 1 → first Tiny Action.
        let tiny = TinyActionCatalog.defaults           // first is "water"
        let step0 = recommend([], tinyActions: tiny, step: 0)
        let step1 = recommend([], tinyActions: tiny, step: 1)
        XCTAssertEqual(step0.kind, .delay(minutes: 5))
        XCTAssertEqual(step1.kind, .tinyAction(id: "water"))
        XCTAssertNotEqual(step1.kind, step0.kind)
        XCTAssertEqual(step1.confidence, .defaulting)
    }

    func testStepOneAfterPrimaryWithNoTinyActionsFallsBackToOtherPrimary() {
        // Step 0 = .delay(5); no Tiny Actions → the other primary, .hold.
        let step1 = recommend([], tinyActions: [], step: 1)
        XCTAssertEqual(step1.kind, .hold)
    }

    func testStepOneAfterHoldWithNoTinyActionsFallsBackToDelay() {
        // Force step 0 = .hold (emerging), then escalate with no Tiny Actions.
        let cravings = many(.hold, used: 5, passed: 5)
        XCTAssertEqual(recommend(cravings).kind, .hold)
        let step1 = recommend(cravings, tinyActions: [], step: 1)
        XCTAssertEqual(step1.kind, .delay(minutes: 5))
        XCTAssertNotEqual(step1.kind, .hold)
    }

    func testStepOneAfterTinyActionBecomesDelay() {
        // Force step 0 = a Tiny Action winner, then escalate → a primary delay.
        let cravings = many(.tinyAction(id: "walk"), used: 5, passed: 5)
        XCTAssertEqual(recommend(cravings).kind, .tinyAction(id: "walk"))
        let step1 = recommend(cravings, tinyActions: TinyActionCatalog.defaults, step: 1)
        XCTAssertEqual(step1.kind, .delay(minutes: 5))
        XCTAssertNotEqual(step1.kind, .tinyAction(id: "walk"))
    }

    func testStepTwoReturnsSafeDefault() {
        XCTAssertEqual(recommend([], tinyActions: TinyActionCatalog.defaults, step: 2), .safeDefault)
    }

    // MARK: - Purity

    func testPurityIdenticalInputsYieldIdenticalOutput() {
        let cravings = many(.hold, used: 5, passed: 5)
            + many(.delay(minutes: 5), used: 5, passed: 2)
        let tiny = TinyActionCatalog.defaults
        XCTAssertEqual(recommend(cravings, tinyActions: tiny, step: 0),
                       recommend(cravings, tinyActions: tiny, step: 0))
        XCTAssertEqual(recommend(cravings, tinyActions: tiny, step: 1),
                       recommend(cravings, tinyActions: tiny, step: 1))
    }

    // MARK: - Config

    func testConfigDefaults() {
        XCTAssertEqual(RecoveryConfig.default.minRecommendationSamples, 5)
        XCTAssertEqual(RecoveryConfig.default.minRecommendationDominanceMargin, 0.2, accuracy: 1e-9)
    }
}
