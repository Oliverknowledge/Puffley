import XCTest
@testable import Puffley

/// The chart accessibility requirement from `docs/phase-5-api-contract.md`
/// (rule 4 / "Chart accessibility"): the trend must be communicable without
/// colour, via `report.accessibilitySummary`. `ProgressChartCard` (Agent A)
/// applies this string as the chart's `.accessibilityLabel` — that wiring is
/// already Agent A's code and out of scope here (`PuffleyTests/Progress/
/// Flow` doesn't touch `Views/`). What this file verifies is the CONTENT of
/// the string itself, across every `ProgressScenario`: non-empty,
/// colour-free, and truthful to the state it describes — the contract this
/// screen's whole accessibility story rests on.
@MainActor
final class ProgressAccessibilitySummaryTests: XCTestCase {

    private let allScenarios: [ProgressScenario] = [
        .empty, .sparse, .normal, .improving, .flat, .worsening, .previousWeekZero, .largeCounts
    ]

    // MARK: Non-empty and colour-free, every scenario

    func testAccessibilitySummaryIsNonEmptyAndColourFreeAcrossEveryScenario() {
        for scenario in allScenarios {
            let summary = ProgressState.preview(scenario).report.accessibilitySummary
            XCTAssertFalse(summary.isEmpty, "\(scenario): accessibilitySummary must not be empty")

            let lower = summary.lowercased()
            for word in ["green", "red", "colour", "color"] {
                XCTAssertFalse(lower.contains(word),
                               "\(scenario): accessibilitySummary (\"\(summary)\") must never rely on colour, found \"\(word)\"")
            }
        }
    }

    // MARK: Truthful per scenario — no fabricated numbers, correct direction

    /// Rule 4's sharpest edge: with zero data there is nothing to report a
    /// percentage of, so the summary must say so in words, never fabricate
    /// a "0%" or any other number that implies a measurement was taken.
    func testEmptyScenarioSummaryDoesNotFabricateANumber() {
        let summary = ProgressState.preview(.empty).report.accessibilitySummary
        XCTAssertFalse(summary.contains("%"), "empty scenario has no data to compute a percentage from")
        XCTAssertTrue(summary.contains("Not enough data"), "empty scenario summary: \"\(summary)\"")
    }

    func testImprovingScenarioSummarySaysTrendingDown() {
        let summary = ProgressState.preview(.improving).report.accessibilitySummary
        XCTAssertTrue(summary.contains("trending down"), "improving scenario summary: \"\(summary)\"")
    }

    func testWorseningScenarioSummarySaysTrendingUp() {
        let summary = ProgressState.preview(.worsening).report.accessibilitySummary
        XCTAssertTrue(summary.contains("trending up"), "worsening scenario summary: \"\(summary)\"")
    }

    func testFlatScenarioSummarySaysHoldingSteady() {
        let summary = ProgressState.preview(.flat).report.accessibilitySummary
        XCTAssertTrue(summary.contains("holding steady"), "flat scenario summary: \"\(summary)\"")
    }

    /// `previousWeekZero` (contract: this week logged normally, the prior 7
    /// days are explicit logged zeros) must read as "no puffs logged last
    /// week" copy, never a fabricated percentage against a zero denominator.
    func testPreviousWeekZeroScenarioSummaryNamesTheNoPriorDataStateNeverAPercentage() {
        let report = ProgressState.preview(.previousWeekZero).report
        XCTAssertEqual(report.weeklyChange, .noPriorData)
        let summary = report.accessibilitySummary
        XCTAssertTrue(summary.contains("No puffs logged last week"), "previousWeekZero scenario summary: \"\(summary)\"")
    }

    /// `largeCounts` is all-estimated (contract: "largeCounts is
    /// all-estimated -> all hollow"); the summary's weekly clause must carry
    /// the estimate caveat rather than presenting a bare precise number.
    func testLargeCountsScenarioMarksItsPercentageAsEstimated() {
        let report = ProgressState.preview(.largeCounts).report
        guard case .change(_, let isEstimate) = report.weeklyChange else {
            return XCTFail("expected largeCounts to reach a computable weekly change, got \(report.weeklyChange)")
        }
        XCTAssertTrue(isEstimate)
        XCTAssertTrue(report.accessibilitySummary.contains("estimated"),
                      "largeCounts scenario summary: \"\(report.accessibilitySummary)\" must flag the estimate")
    }

    // MARK: The latest-logged clause never claims a trailing gap's non-existent count

    /// `sparse` (contract: "exactly 2 logged days") leaves most of the
    /// 14-day window as gaps, including — depending on which offsets are
    /// logged — potentially the most recent day. The summary's "latest
    /// logged day" clause must describe the most recent LOGGED day, never
    /// silently attribute a count to a gap.
    func testSparseScenarioLatestClauseDescribesALoggedDayNotAGap() {
        let report = ProgressState.preview(.sparse).report
        let latestLogged = report.days.last { $0.hasAnyEntries }
        guard let latestLogged else {
            return XCTFail("sparse scenario should have at least one logged day")
        }
        XCTAssertTrue(
            report.accessibilitySummary.contains("\(latestLogged.actual) of a target of \(latestLogged.target)"),
            "sparse scenario summary (\"\(report.accessibilitySummary)\") must cite the latest LOGGED day's real actual/target"
        )
    }
}
