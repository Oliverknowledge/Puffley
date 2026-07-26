import XCTest
@testable import Puffley

/// The end of the consultation, tested as the thing it is supposed to be: the moment the
/// app starts behaving differently.
///
/// The unit tests around `ContinuityTaperActivation` prove the mapping is right. This
/// proves it is actually *reached* — which is the part that was broken. Everything below
/// the surface worked; the production call site simply never passed the stores, so
/// approval wrote a document and the app carried on as before.
@MainActor
final class PlanChangesTheAppTests: XCTestCase {

    /// Approve the fixture draft with real (in-memory) stores attached and return what
    /// each one ended up holding.
    private func approve(existing: TaperPlan?) throws
        -> (taper: TaperPlan?, complete: Bool, goal: RecoveryGoal?) {
        let onboarding = InMemoryOnboardingStore()
        if let existing {
            try onboarding.save(plan: existing, baseline: Int(existing.anchorValue), pace: .steady)
            try onboarding.markComplete()
        }
        let goals = RecoveryGoalStore(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)

        let session = ClinicSessionState(clinicianName: "Dr Amara Chen",
                                        goalStore: goals,
                                        onboardingStore: onboarding)
        session.patientFirstName = "Sam"
        session.seed(.clinicianApproval, draft: ClinicPreviewFixture.draft(), patientVerified: true)
        session.clinicianApproves()

        return (try? onboarding.loadPlan(),
                (try? onboarding.loadIsComplete()) ?? false,
                goals.load())
    }

    /// The whole point. A consultation that names a starting number must move the number
    /// the app computes with — not just the number it displays.
    func testApprovingAPlanMovesTheRunningTaper() throws {
        let before = TaperPlan(anchorValue: 60, anchorDate: Date(timeIntervalSince1970: 0),
                               weeklyReductionRate: 0.10, floorTarget: 1)
        let after = try approve(existing: before)

        let taper = try XCTUnwrap(after.taper, "no taper was written at all")
        XCTAssertNotEqual(taper.anchorValue, 60,
                          """
                          The app is still running the old baseline. This is the exact \
                          defect: the plan is stored and displayed, and nothing the app \
                          actually computes with has changed.
                          """)
        guard let fixtureCurrent = ClinicPreviewFixture.draft().taper?.currentPerDay.value else {
            return XCTFail("the fixture must carry a taper for this test to mean anything")
        }
        XCTAssertEqual(taper.anchorValue, Double(fixtureCurrent),
                       "the running anchor must be the number the clinician said")
    }

    /// Onboarding must read as complete afterwards, or `loadPlan()` keeps returning nil
    /// and the write above has no effect on anything that reads it.
    func testTheAppKnowsItHasAPlanToRun() throws {
        let after = try approve(existing: nil)
        XCTAssertTrue(after.complete,
                      "a clinician-issued taper means there is a plan to run")
        XCTAssertNotNil(after.taper)
    }

    /// The goal is written too — it was, before this change, but it is part of the same
    /// promise and worth pinning at the same place.
    func testApprovingAPlanRecordsTheGoal() throws {
        XCTAssertNotNil(try approve(existing: nil).goal)
    }

    /// A session with no stores must still approve cleanly. Previews and tests construct
    /// one that way, and approval reaching a real store from a preview would be worse
    /// than approval writing nothing.
    func testApprovalWithoutStoresStillSucceeds() {
        let session = ClinicSessionState(clinicianName: "Dr Amara Chen")
        session.patientFirstName = "Sam"
        session.seed(.clinicianApproval, draft: ClinicPreviewFixture.draft(), patientVerified: true)
        session.clinicianApproves()

        if case .failed(let message) = session.phase {
            XCTFail("approval failed with no stores attached: \(message)")
        }
    }
}
