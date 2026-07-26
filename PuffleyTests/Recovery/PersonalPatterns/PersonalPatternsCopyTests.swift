import XCTest
@testable import Puffley

/// Agent A — exact, observational copy shapes (personal-patterns contract §6, P2).
final class PersonalPatternsCopyTests: XCTestCase {

    private let start = PPFixtures.date(day: 0)
    private let end = PPFixtures.date(day: 8)

    private func finding(kind: FindingKind = .contextIntervention,
                         context: String = "social",
                         intervention: String? = "a five-minute pause",
                         passed: Int = 6, total: Int = 9, days: Int = 8,
                         confidence: PatternConfidence = .moderate,
                         comparison: PatternComparison? = nil,
                         limitation: LimitationReason? = nil) -> PersonalPatternFinding {
        PersonalPatternFinding(id: "x", kind: kind, contextLabel: context, interventionLabel: intervention,
                               passedCount: passed, totalCount: total, distinctDays: days,
                               observationStart: start, observationEnd: end, confidence: confidence,
                               comparison: comparison, limitationReason: limitation)
    }

    func testFindingSentenceIsObservational() {
        XCTAssertEqual(PersonalPatternsCopy.findingSentence(finding()),
                       "A five-minute pause was followed by the craving passing in 6 of 9 recorded social moments.")
    }

    func testHardestContextSentence() {
        let f = finding(kind: .hardestContext, context: "work-related", intervention: nil, passed: 1, total: 5, days: 4)
        XCTAssertEqual(PersonalPatternsCopy.findingSentence(f),
                       "Work-related cravings have been harder lately — the craving passed in 1 of 5 recorded moments over the past two weeks.")
    }

    func testComparisonSentenceNeverRanks() {
        let c = PatternComparison(aLabel: "prepared moments", aPassed: 5, aTotal: 5,
                                  bLabel: "other moments", bPassed: 1, bTotal: 5)
        let f = finding(kind: .preparedComparison, context: "prepared and unprepared moments",
                        intervention: nil, comparison: c)
        XCTAssertEqual(PersonalPatternsCopy.findingSentence(f),
                       "In prepared moments, the craving passed in 5 of 5; in other moments, 1 of 5.")
    }

    func testTiedComparisonSaysSimilar() {
        let c = PatternComparison(aLabel: "prepared moments", aPassed: 3, aTotal: 5,
                                  bLabel: "other moments", bPassed: 4, bTotal: 6)
        let f = finding(kind: .preparedComparison, comparison: c, limitation: .tiedResults)
        XCTAssertTrue(PersonalPatternsCopy.findingSentence(f).hasSuffix("These have looked similar so far."))
    }

    func testCoverageChipPluralisation() {
        XCTAssertEqual(PersonalPatternsCopy.coverageChip(finding(total: 9, days: 8, confidence: .moderate)),
                       "Moderate observation · 9 moments across 8 days")
        XCTAssertEqual(PersonalPatternsCopy.coverageChip(finding(total: 1, days: 1, confidence: .early)),
                       "Early observation · 1 moment across 1 day")
    }

    func testLearningLineCountAndSpread() {
        XCTAssertEqual(PersonalPatternsCopy.learningLine(LearningState(id: "l", contextLabel: "social", attemptsSoFar: 1, attemptsNeeded: 2)),
                       "2 more recorded moments before an early observation about social cravings.")
        XCTAssertEqual(PersonalPatternsCopy.learningLine(LearningState(id: "l", contextLabel: "social", attemptsSoFar: 2, attemptsNeeded: 1)),
                       "1 more recorded moment before an early observation about social cravings.")
        // attemptsNeeded == 0 → the count gate is met but the days are not.
        XCTAssertTrue(PersonalPatternsCopy.learningLine(LearningState(id: "l", contextLabel: "social", attemptsSoFar: 3, attemptsNeeded: 0))
            .contains("on different days"))
    }

    func testPlansHonouredLine() {
        XCTAssertEqual(PersonalPatternsCopy.plansHonouredLine(
            PlansHonouredSummary(followed: 8, partial: 0, preparedTotal: 10, windowLabel: "the past two weeks")),
                       "You followed your prepared action in 8 of 10 recorded prepared moments the past two weeks.")
        XCTAssertTrue(PersonalPatternsCopy.plansHonouredLine(
            PlansHonouredSummary(followed: 3, partial: 2, preparedTotal: 6, windowLabel: "this week"))
            .contains("2 more were partly followed."))
    }

    func testEmptyOverviewIsHonest() {
        XCTAssertEqual(PersonalPatternsCopy.overview(.empty),
                       "There is not enough information yet for Puffley to note a pattern. Keep leaning on whatever helps you in the moment.")
    }

    func testOverviewLeadsWithTopFinding() {
        let report = PersonalPatternsReport(findings: [finding()], learning: [], plansHonoured: nil,
                                            observationStart: start, observationEnd: end,
                                            distinctDays: 8, lastUpdated: end)
        XCTAssertTrue(PersonalPatternsCopy.overview(report).contains("6 of 9 recorded social moments"))
        XCTAssertLessThanOrEqual(PersonalPatternsCopy.overview(report).count, 320)
    }

    func testHowCalculatedMentionsSelectionBias() {
        let body = PersonalPatternsCopy.howCalculatedBody()
        XCTAssertFalse(body.isEmpty)
        XCTAssertTrue(body.lowercased().contains("at random"), "must acknowledge interventions were not randomised")
    }

    func testDisclaimerIsPresent() {
        XCTAssertFalse(PersonalPatternsCopy.observationalDisclaimer().isEmpty)
    }
}
