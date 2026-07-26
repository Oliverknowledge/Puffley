import XCTest
@testable import Puffley

/// Where an approved plan actually goes.
///
/// The consultation runs **on the patient's own phone** (Settings → For clinicians), so
/// the plan's destination is this device. It used to be issued only as a QR code, which
/// left the shipping flow asking a phone to photograph its own screen — the QR was
/// correct when the clinician had a separate web console, and became vestigial when
/// recording moved into the app.
///
/// Approval now writes the plan here. That is not a weakening of consent: an imported
/// plan asks `PendingPlanConsentSheet` because a link can be sent by anyone, whereas
/// this plan has just passed two explicit human gates on this device.
@MainActor
final class ClinicPlanActivationTests: XCTestCase {

    // MARK: - The plan lands on this device

    func testApprovalWritesThePlanToThisDevice() {
        let store = InMemoryContinuityPlanStore()
        let session = approvedSession(store: store)

        XCTAssertNil(store.currentPlan(), "nothing is stored before approval")
        session.clinicianApproves()

        let stored = store.currentPlan()
        XCTAssertNotNil(stored, "the approved plan must be in force on this phone")
        XCTAssertEqual(stored?.goal.text, ClinicPreviewFixture.draft().goal.text)
        XCTAssertTrue(session.planActivatedOnThisDevice)
    }

    func testTheStoredPlanCarriesTheClinicianAndTheirBoundaries() {
        let store = InMemoryContinuityPlanStore()
        approvedSession(store: store).clinicianApproves()

        let stored = store.currentPlan()
        XCTAssertEqual(stored?.clinician.displayName, "Dr Chen")
        XCTAssertTrue(stored?.prohibits(.medication) ?? false)
        XCTAssertFalse(stored?.allowedInterventions.isEmpty ?? true)
    }

    /// The whole reason this matters: an activated plan immediately governs the
    /// craving flow, which is the behaviour the QR-only handoff never reached.
    func testTheActivatedPlanImmediatelyGovernsTheCravingFlow() throws {
        let store = InMemoryContinuityPlanStore()
        approvedSession(store: store).clinicianApproves()

        let plan = try XCTUnwrap(store.currentPlan())
        let craving = CravingState(store: InMemoryCravingStore(),
                                   notifications: NoopNotificationScheduler(),
                                   tinyActionStore: InMemoryTinyActionStore(),
                                   continuityPlan: plan)
        XCTAssertEqual(craving.continuityEndorsement?.clinician, "Dr Chen",
                       "the plan approved in the room should be steering Puffley straight away")
    }

    // MARK: - A failed write is never dressed as success

    func testAFailedWriteReachesTheFailureScreenRatherThanHandoff() {
        let session = approvedSession(store: FailingPlanStore())
        session.clinicianApproves()

        guard case .failed = session.phase else {
            return XCTFail("a plan that could not be saved must not present as issued")
        }
        XCTAssertFalse(session.planActivatedOnThisDevice)
    }

    /// The consultation is not lost when the write fails — the clinician can retry.
    func testAFailedWriteKeepsTheDraftForRecovery() {
        let session = approvedSession(store: FailingPlanStore())
        session.clinicianApproves()
        session.recover()
        XCTAssertEqual(session.phase, .review)
        XCTAssertNotNil(session.draft)
    }

    // MARK: - The gates are unchanged

    func testApprovalStillRequiresThePatientToHaveVerified() {
        let store = InMemoryContinuityPlanStore()
        let session = ClinicSessionState(clinicianName: "Dr Chen", planStore: store)
        session.seed(.clinicianApproval, draft: ClinicPreviewFixture.draft(), patientVerified: false)

        session.clinicianApproves()

        XCTAssertNil(store.currentPlan(), "no patient verification, no plan")
        XCTAssertFalse(session.planActivatedOnThisDevice)
    }

    /// Writing directly must not have created a route around the unattributed
    /// attribution gate.
    func testAnUnconfirmedUnattributedDraftNeverReachesTheStore() {
        let store = InMemoryContinuityPlanStore()
        let session = ClinicSessionState(clinicianName: "Dr Chen", planStore: store)
        session.seed(.review, draft: ClinicPreviewFixture.unattributedDraft())

        session.presentToPatient()   // refused: attribution unconfirmed
        session.clinicianApproves()  // and so is this

        XCTAssertNil(store.currentPlan())
        XCTAssertEqual(session.phase, .review)
    }

    /// The QR is still produced — it remains the right transport when the clinician
    /// recorded on their own device.
    func testTheHandoffCodeIsStillIssuedAlongsideActivation() {
        let session = approvedSession(store: InMemoryContinuityPlanStore())
        session.clinicianApproves()

        guard case .handoff(_, let code) = session.phase else {
            return XCTFail("approval should still reach the handoff screen")
        }
        XCTAssertFalse(code.isEmpty)
        XCTAssertNoThrow(try ContinuityPlanCode.decode(code), "and the code must still be a real plan")
    }

    // MARK: - Helpers

    private func approvedSession(store: ContinuityPlanStore) -> ClinicSessionState {
        let session = ClinicSessionState(clinicianName: "Dr Chen", planStore: store)
        session.seed(.clinicianApproval, draft: ClinicPreviewFixture.draft(clinician: "Dr Chen"),
                     patientVerified: true)
        return session
    }

    /// A store whose disk is full, in effect. Exists to prove the approval path treats
    /// a failed write as a failure rather than shrugging it off.
    private final class FailingPlanStore: ContinuityPlanStore, @unchecked Sendable {
        struct Failure: Error {}
        func currentPlan() throws -> ContinuityPlan? { nil }
        func replace(with plan: ContinuityPlan) throws { throw Failure() }
        func removePlan() throws { throw Failure() }
    }
}
