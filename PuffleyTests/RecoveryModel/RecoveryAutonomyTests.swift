import XCTest
@testable import Puffley

/// Progressive autonomy must be EARNED from real evidence and must fall when a
/// settled pattern breaks — never faked. These lock the stage transitions.
final class RecoveryAutonomyTests: XCTestCase {

    private func ep(daysAgo: Int, outcome: String) -> EpisodeSummary {
        EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17,
                       source: "claude", interpretation: "", proposedActionID: "startPreparedPause",
                       accepted: true, outcome: outcome, learningApplied: "",
                       occurredAt: Date().addingTimeInterval(Double(-daysAgo) * 86_400), descriptor: "stress")
    }

    func testNoEvidenceIsLearning() {
        let a = RecoveryAutonomy.assess(contextLabel: "work", episodes: [])
        XCTAssertEqual(a.stage, .learning)
        XCTAssertEqual(a.confidencePercent, 0)
    }

    func testFewEpisodesStayLearning() {
        let eps = [ep(daysAgo: 1, outcome: "passed"), ep(daysAgo: 2, outcome: "passed")]
        XCTAssertEqual(RecoveryAutonomy.assess(contextLabel: "work", episodes: eps).stage, .learning)
    }

    func testThreeToFourBecomesAssisted() {
        let eps = [ep(daysAgo: 1, outcome: "passed"), ep(daysAgo: 3, outcome: "vaped"),
                   ep(daysAgo: 5, outcome: "passed")]
        XCTAssertEqual(RecoveryAutonomy.assess(contextLabel: "work", episodes: eps).stage, .assisted)
    }

    func testConsistentHistoryBecomesTrusted() {
        // 6 recent, mostly one-way → trusted, high confidence.
        let eps = (1...6).map { ep(daysAgo: $0, outcome: $0 == 6 ? "vaped" : "passed") }
        let a = RecoveryAutonomy.assess(contextLabel: "work", episodes: eps)
        XCTAssertEqual(a.stage, .trusted)
        XCTAssertGreaterThanOrEqual(a.confidencePercent, 75)
    }

    func testBrokenSettledPatternBecomesAdaptive() {
        // A strongly settled "passed" history, then the most recent flips to vaped.
        var eps = (2...6).map { ep(daysAgo: $0, outcome: "passed") }   // 5 prior, all passed
        eps.insert(ep(daysAgo: 0, outcome: "vaped"), at: 0)            // latest contradicts
        let a = RecoveryAutonomy.assess(contextLabel: "work", episodes: eps)
        XCTAssertEqual(a.stage, .adaptive)
        XCTAssertLessThanOrEqual(a.confidencePercent, 50, "curiosity never claims high certainty")
    }

    func testStaleEvidenceDoesNotGrantTrust() {
        // 6 consistent but all long ago → not current → drops out of trusted.
        let eps = (1...6).map { ep(daysAgo: 40 + $0, outcome: "passed") }
        XCTAssertNotEqual(RecoveryAutonomy.assess(contextLabel: "work", episodes: eps).stage, .trusted)
    }
}
