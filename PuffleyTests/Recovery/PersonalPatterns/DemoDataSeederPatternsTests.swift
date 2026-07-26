#if DEBUG
import XCTest
@testable import Puffley

/// Proves the demo persona's seeded cravings TRUTHFULLY produce the Personal
/// Patterns findings the walkthrough shows — no hardcoded UI (personal-patterns
/// completion criteria). Every displayed statement traces back to these records.
final class DemoDataSeederPatternsTests: XCTestCase {

    private func seededReport() -> PersonalPatternsReport {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_720_000_000)   // fixed → reproducible
        let cravings = InMemoryCravingStore()
        DemoDataSeeder.seedIfRequested(onboarding: InMemoryOnboardingStore(),
                                       puffs: InMemoryPuffStore(),
                                       targets: InMemoryDailyTargetStore(),
                                       cravings: cravings, calendar: cal, now: now)
        return PersonalPatternsEngine.report(cravings: (try? cravings.all()) ?? [], now: now, calendar: cal)
    }

    func testWorkPauseIsAModerateFinding() {
        let f = seededReport().findings.first { $0.id == "contextIntervention|work|delay:5" }
        XCTAssertNotNil(f, "seeded work + 5-minute pause finding")
        XCTAssertEqual(f?.passedCount, 6)
        XCTAssertEqual(f?.totalCount, 9)
        XCTAssertEqual(f?.distinctDays, 9)
        XCTAssertEqual(f?.confidence, .moderate)
    }

    func testSocialWalkAndAlcoholPauseAreEarlyFindings() {
        let report = seededReport()
        let social = report.findings.first { $0.id == "contextIntervention|social|tiny:walk" }
        XCTAssertEqual(social?.passedCount, 4)
        XCTAssertEqual(social?.totalCount, 5)
        XCTAssertEqual(social?.confidence, .early)

        let alcohol = report.findings.first { $0.id == "contextIntervention|alcohol|delay:5" }
        XCTAssertEqual(alcohol?.passedCount, 1)
        XCTAssertEqual(alcohol?.totalCount, 4)
        XCTAssertEqual(alcohol?.confidence, .early)
    }

    func testBoredomIsAColdStartLearningState() {
        let report = seededReport()
        XCTAssertFalse(report.findings.contains { $0.id.contains("boredom") }, "not enough for a finding")
        XCTAssertTrue(report.learning.contains { $0.id == "learning|boredom" }, "a learning state instead")
    }

    func testAlcoholIsTheHarderLatelyContext() {
        let hardest = seededReport().findings.first { $0.kind == .hardestContext }
        XCTAssertNotNil(hardest, "a 'harder lately' context (low in-window pass rate)")
        // alcohol seeded 1 of 4 passed → the only context under the pass-rate floor.
        XCTAssertEqual(hardest?.passedCount, 1)
        XCTAssertEqual(hardest?.totalCount, 4)
    }

    func testPlansHonouredSeparateFromOutcome() {
        let plans = seededReport().plansHonoured
        XCTAssertEqual(plans?.followed, 4, "4 prepared moments followed")
        XCTAssertEqual(plans?.partial, 1)
        XCTAssertEqual(plans?.preparedTotal, 5)
        // One of those followed moments still ended in a vape — plans-honoured never
        // stands in for the outcome (the work finding still counts it as a non-pass).
        let work = seededReport().findings.first { $0.id == "contextIntervention|work|delay:5" }
        XCTAssertEqual(work?.passedCount, 6, "following the plan is not the same as passing")
    }
}
#endif
