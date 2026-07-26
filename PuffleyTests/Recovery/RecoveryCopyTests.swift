import XCTest
@testable import Puffley

/// §4 — mode-aware copy. Factual = observation + evidence only; Encouraging adds
/// a restrained lead-in only when logging is stable; Minimal opts out entirely.
/// Windows render on a 12-hour clock with no minutes ("4–6 PM"); numbers come
/// only from the insight.
final class RecoveryCopyTests: XCTestCase {

    private func window(_ start: Int, _ end: Int, events: Int = 23, days: Int = 14, runnerUp: Int = 8) -> RiskWindow {
        RiskWindow(startHour: start, endHour: end, eventCount: events, distinctDays: days, runnerUpCount: runnerUp)
    }

    private func insight(window: RiskWindow?,
                         consistency: LoggingConsistency = .stable,
                         dataState: DataState = .sufficient,
                         spanDays: Int = 14,
                         comparison: PreparednessComparison? = nil,
                         confidence: InsightConfidence = .tentative) -> RecoveryInsight {
        let evidence = InsightEvidence(totalEvents: 0, observationSpanDays: spanDays, loggedDays: 0,
                                       bucketCounts: Array(repeating: 0, count: 12), bucketHours: 2)
        return RecoveryInsight(riskWindow: window, confidence: confidence,
                               loggingConsistency: consistency, dataState: dataState,
                               comparison: comparison, evidence: evidence)
    }

    // MARK: - window rendering (12-hour clock, no minutes)

    func testWindowRenderingVariants() throws {
        let cases: [(RiskWindow, String)] = [
            (window(16, 18), "Your most-recorded window is 4–6 PM."),
            (window(8, 10), "Your most-recorded window is 8–10 AM."),
            (window(0, 2), "Your most-recorded window is 12–2 AM."),
            (window(12, 14), "Your most-recorded window is 12–2 PM."),
            (window(10, 12), "Your most-recorded window is 10 AM–12 PM."),
            (window(22, 24), "Your most-recorded window is 10 PM–12 AM."),
        ]
        for (w, expected) in cases {
            XCTAssertEqual(RecoveryCopy.headline(insight(window: w), mode: .factual), expected)
        }
    }

    // MARK: - evidence line

    func testEvidenceLineUsesWindowCountAndSpan() throws {
        let line = RecoveryCopy.evidenceLine(insight(window: window(16, 18, events: 23), spanDays: 14),
                                             mode: .factual)
        XCTAssertEqual(line, "23 logged events in that window, across 14 days.")
    }

    func testEvidenceLineSingularForms() throws {
        let line = RecoveryCopy.evidenceLine(insight(window: window(16, 18, events: 1, days: 1), spanDays: 1),
                                             mode: .factual)
        XCTAssertEqual(line, "1 logged event in that window, across 1 day.")
    }

    // MARK: - encouraging framing gated on stable logging

    func testEncouragingAddsLeadInOnlyWhenStable() throws {
        let stable = insight(window: window(16, 18), consistency: .stable)
        XCTAssertEqual(RecoveryCopy.headline(stable, mode: .encouraging),
                       "You've been logging consistently. Your most-recorded window is 4–6 PM.")

        let unstable = insight(window: window(16, 18), consistency: .unstable)
        XCTAssertEqual(RecoveryCopy.headline(unstable, mode: .encouraging),
                       RecoveryCopy.headline(unstable, mode: .factual),
                       "unstable logging → encouraging falls back to factual")
    }

    // MARK: - minimal opts out of every interpretive line

    func testMinimalReturnsEmptyEverywhere() throws {
        let i = insight(window: window(16, 18), comparison: PreparednessComparison(preparedResisted: 6, preparedTotal: 8, unpreparedResisted: 9, unpreparedTotal: 20))
        XCTAssertEqual(RecoveryCopy.headline(i, mode: .minimal), "")
        XCTAssertEqual(RecoveryCopy.evidenceLine(i, mode: .minimal), "")
        XCTAssertEqual(RecoveryCopy.learningState(i, mode: .minimal), "")
        XCTAssertEqual(RecoveryCopy.offerPrompt(minutes: 5, mode: .minimal), "")
        XCTAssertEqual(RecoveryCopy.accessibilitySummary(i, mode: .minimal), "")
    }

    // MARK: - learning states (§7)

    func testLearningStateForSparse() throws {
        let i = insight(window: nil, consistency: .unknown, dataState: .sparse)
        XCTAssertEqual(RecoveryCopy.learningState(i, mode: .factual), "Puffley is still learning your rhythm.")
    }

    func testLearningStateForInconsistent() throws {
        let i = insight(window: nil, consistency: .unstable, dataState: .sufficient)
        XCTAssertEqual(RecoveryCopy.learningState(i, mode: .factual),
                       "Puffley needs a bit more consistent information first.")
    }

    func testLearningStateForSufficientButNoDominantWindow() throws {
        let i = insight(window: nil, consistency: .stable, dataState: .sufficient)
        XCTAssertEqual(RecoveryCopy.learningState(i, mode: .factual), "No single window stands out yet.")
    }

    func testLearningStateEmptyWhenWindowPresent() throws {
        let i = insight(window: window(16, 18))
        XCTAssertEqual(RecoveryCopy.learningState(i, mode: .factual), "")
    }

    // MARK: - offer prompt

    func testOfferPrompt() throws {
        XCTAssertEqual(RecoveryCopy.offerPrompt(minutes: 5, mode: .factual),
                       "Prepare a 5-minute delay for this window?")
    }

    // MARK: - comparison line (§6)

    func testComparisonLine() throws {
        let c = PreparednessComparison(preparedResisted: 6, preparedTotal: 8, unpreparedResisted: 9, unpreparedTotal: 20)
        XCTAssertEqual(RecoveryCopy.comparisonLine(c),
                       "In prepared windows: 6 of 8 passed. In other windows: 9 of 20.")
    }

    func testComparisonLineEmptyWhenNil() throws {
        XCTAssertEqual(RecoveryCopy.comparisonLine(nil), "")
    }

    // MARK: - accessibility summary

    func testAccessibilitySummaryWithWindow() throws {
        let i = insight(window: window(16, 18, events: 23), spanDays: 14)
        XCTAssertEqual(RecoveryCopy.accessibilitySummary(i, mode: .factual),
                       "Your most-recorded window is 4–6 PM. 23 logged events in that window, across 14 days.")
    }

    func testAccessibilitySummaryWithoutWindow() throws {
        let i = insight(window: nil, consistency: .unknown, dataState: .sparse)
        XCTAssertEqual(RecoveryCopy.accessibilitySummary(i, mode: .factual),
                       "Puffley is still learning your rhythm.")
    }
}
