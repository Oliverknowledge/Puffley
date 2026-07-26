import XCTest
@testable import Puffley

/// Approving a plan must change what the app **does**, not only what it says.
///
/// This suite exists because it didn't. `clinicianApproves` wrote the plan document and
/// the recovery goal, and every surface that displays the clinician's numbers picked them
/// up — so the Passport read "Dr Chen agreed — 5 a day" while Today kept computing "puffs
/// left" from whatever baseline onboarding had guessed. The only route from a plan into
/// the running taper was onboarding pre-fill, which helps nobody who has already
/// onboarded, i.e. everyone.
final class ContinuityTaperActivationTests: XCTestCase {

    private func plan(current: Int?, target: Int? = nil, percent: Int? = nil,
                      clinician: String = "Dr Amara Chen") -> ContinuityPlan {
        let quote = "you're on about \(current ?? 0) a day"
        return ContinuityPlan(
            planId: UUID().uuidString,
            issuedAt: Date(),
            clinician: .init(displayName: clinician),
            patientFirstName: "Sam",
            goal: .init(text: "Cut down gradually", source: quote),
            prohibitedTopics: [.init(topic: .medication, source: quote)],
            confidence: .init(overall: .medium),
            taper: current.map { c in
                .init(currentPerDay: .init(value: c, source: quote),
                      targetPerDay: target.map { .init(value: $0, source: quote) },
                      weeklyReductionPercent: percent)
            })
    }

    private let existing = TaperPlan(anchorValue: 60, anchorDate: Date(timeIntervalSince1970: 0),
                                     weeklyReductionRate: 0.10, floorTarget: 1)

    // MARK: - The number the app runs on

    /// The headline: the clinician's spoken number becomes the taper's anchor.
    func testTheCliniciansNumberBecomesTheRunningBaseline() throws {
        let activated = try XCTUnwrap(
            ContinuityTaperActivation.plan(from: plan(current: 15), existing: existing))

        XCTAssertEqual(activated.anchorValue, 15,
                       "the app must run on the number the clinician said, not the old guess")
        XCTAssertNotEqual(activated.anchorValue, existing.anchorValue)
    }

    /// The anchor is re-dated to now: the taper descends from where the patient is today,
    /// not from where onboarding put them weeks ago. Anchoring to the old date would make
    /// the very first target already several weeks into the curve.
    func testTheAnchorIsRedatedToNow() throws {
        let now = Date()
        let activated = try XCTUnwrap(
            ContinuityTaperActivation.plan(from: plan(current: 15), existing: existing, now: now))
        XCTAssertEqual(activated.anchorDate.timeIntervalSince1970, now.timeIntervalSince1970,
                       accuracy: 1)
    }

    /// A spoken rate becomes the running rate.
    func testASpokenRateIsApplied() throws {
        let activated = try XCTUnwrap(ContinuityTaperActivation.plan(
            from: plan(current: 20, percent: 15), existing: existing))
        XCTAssertEqual(activated.weeklyReductionRate, TaperPace.faster.weeklyReductionRate)
    }

    /// No spoken rate means the patient's existing pace is untouched. Substituting a
    /// default would be inventing a clinical decision — the exact failure the grounding
    /// apparatus exists to prevent.
    func testAnUnspokenRateLeavesThePatientsPaceAlone() throws {
        let activated = try XCTUnwrap(ContinuityTaperActivation.plan(
            from: plan(current: 15, target: 5), existing: existing))
        XCTAssertEqual(activated.weeklyReductionRate, existing.weeklyReductionRate,
                       "an unsaid rate is not a request to change the rate")
    }

    // MARK: - What a plan may NOT do

    /// The floor is the app's, not the consultation's. A spoken target of 0 must not
    /// become a daily limit of 0 — that computes "no puffs allowed today" for someone
    /// still cutting down, which can only be failed. The quit intent lives in
    /// `RecoveryGoal`, which says it in words.
    func testATargetOfZeroDoesNotBecomeAFloorOfZero() throws {
        let activated = try XCTUnwrap(ContinuityTaperActivation.plan(
            from: plan(current: 15, target: 0), existing: existing))
        XCTAssertEqual(activated.floorTarget, existing.floorTarget)
        XCTAssertGreaterThan(activated.floorTarget, 0)
    }

    /// A plan with no numbers changes nothing. The clinician who discussed only triggers
    /// did not ask for a new baseline.
    func testAPlanWithNoTaperChangesNothing() {
        XCTAssertNil(ContinuityTaperActivation.plan(from: plan(current: nil), existing: existing))
    }

    /// An unattributable plan may not move the app's behaviour — the same bar
    /// `ContinuityAuthority` applies everywhere else.
    func testAnUnattributablePlanChangesNothing() {
        XCTAssertNil(ContinuityTaperActivation.plan(
            from: plan(current: 15, clinician: "   "), existing: existing))
    }

    func testNoPlanChangesNothing() {
        XCTAssertNil(ContinuityTaperActivation.plan(from: nil, existing: existing))
    }

    // MARK: - Baseline and pace persisted alongside

    func testBaselineAndPaceFollowTheClinician() throws {
        let got = try XCTUnwrap(ContinuityTaperActivation.baselineAndPace(
            from: plan(current: 15, percent: 5), existingRate: 0.10))
        XCTAssertEqual(got.baseline, 15)
        XCTAssertEqual(got.pace, .gentle)
    }

    /// With no spoken rate, the pace matched back from the patient's existing rate.
    func testPaceFallsBackToTheExistingRate() throws {
        let got = try XCTUnwrap(ContinuityTaperActivation.baselineAndPace(
            from: plan(current: 15), existingRate: TaperPace.faster.weeklyReductionRate))
        XCTAssertEqual(got.pace, .faster)
    }

    // MARK: - Fresh install

    /// No prior plan is the fresh-install case, and it must work rather than refuse:
    /// a patient whose first contact with Puffley is their clinician's plan should get
    /// that plan, not an empty app.
    func testItWorksWithNoExistingPlan() throws {
        let activated = try XCTUnwrap(
            ContinuityTaperActivation.plan(from: plan(current: 30, percent: 10), existing: nil))
        XCTAssertEqual(activated.anchorValue, 30)
        XCTAssertEqual(activated.weeklyReductionRate, TaperPace.steady.weeklyReductionRate)
        XCTAssertEqual(activated.floorTarget, 1)
    }
}
