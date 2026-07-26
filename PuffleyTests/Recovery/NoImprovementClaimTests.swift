import XCTest
@testable import Puffley

/// §3b / §4 — the frozen guarantee: this phase produces NO causal, trend, or
/// improvement language in ANY mode or state. Every string the copy layer can
/// emit, across the full matrix of insights × modes, is scanned against a
/// denylist. If this test ever fails, copy has started making a claim the
/// evidence does not support.
final class NoImprovementClaimTests: XCTestCase {

    /// Causal / improvement / trend language that must never appear (contract §3b).
    private let denylist = [
        "disappeared", "went down", "went up", "improved", "improve", "beat", "cured",
        "no longer", "graduated", "because of", "thanks to", "trend", "decreased", "reduced",
    ]

    private func makeInsight(window: RiskWindow?,
                             consistency: LoggingConsistency,
                             dataState: DataState,
                             confidence: InsightConfidence,
                             comparison: PreparednessComparison?) -> RecoveryInsight {
        let evidence = InsightEvidence(totalEvents: 42, observationSpanDays: 14, loggedDays: 12,
                                       bucketCounts: Array(repeating: 0, count: 12), bucketHours: 2)
        return RecoveryInsight(riskWindow: window, confidence: confidence,
                               loggingConsistency: consistency, dataState: dataState,
                               comparison: comparison, evidence: evidence)
    }

    /// A representative window plus every no-window state, stable and unstable.
    private var insightMatrix: [RecoveryInsight] {
        let win = RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 8)
        let comparison = PreparednessComparison(preparedResisted: 6, preparedTotal: 8,
                                                unpreparedResisted: 9, unpreparedTotal: 20)
        return [
            .empty,
            makeInsight(window: nil, consistency: .unknown, dataState: .empty, confidence: .insufficient, comparison: nil),
            makeInsight(window: nil, consistency: .unknown, dataState: .sparse, confidence: .insufficient, comparison: nil),
            makeInsight(window: nil, consistency: .stable, dataState: .sufficient, confidence: .insufficient, comparison: nil),
            makeInsight(window: nil, consistency: .unstable, dataState: .sufficient, confidence: .insufficient, comparison: nil),
            makeInsight(window: win, consistency: .stable, dataState: .sufficient, confidence: .tentative, comparison: comparison),
            makeInsight(window: win, consistency: .stable, dataState: .sufficient, confidence: .established, comparison: comparison),
            makeInsight(window: win, consistency: .unstable, dataState: .sufficient, confidence: .tentative, comparison: nil),
        ]
    }

    private func allStrings(for insight: RecoveryInsight, mode: PresentationMode) -> [String] {
        [
            RecoveryCopy.headline(insight, mode: mode),
            RecoveryCopy.evidenceLine(insight, mode: mode),
            RecoveryCopy.learningState(insight, mode: mode),
            RecoveryCopy.accessibilitySummary(insight, mode: mode),
            RecoveryCopy.comparisonLine(insight.comparison),
        ]
    }

    func testNoModeOrStateEmitsCausalOrImprovementLanguage() throws {
        var scanned = 0
        for insight in insightMatrix {
            for mode in PresentationMode.allCases {
                for text in allStrings(for: insight, mode: mode) {
                    scanned += 1
                    let lower = text.lowercased()
                    for banned in denylist {
                        XCTAssertFalse(lower.contains(banned),
                                       "Copy emitted forbidden language '\(banned)' in \(mode): \"\(text)\"")
                    }
                }
            }
        }
        XCTAssertGreaterThan(scanned, 0, "the matrix must actually exercise the copy layer")
    }

    func testOfferPromptsAcrossDurationsAreClean() throws {
        for minutes in [2, 5, 10, 15] {
            for mode in PresentationMode.allCases {
                let text = RecoveryCopy.offerPrompt(minutes: minutes, mode: mode).lowercased()
                for banned in denylist {
                    XCTAssertFalse(text.contains(banned), "offer prompt emitted '\(banned)': \(text)")
                }
            }
        }
    }

    /// The engine itself, over real fixtures, must also never yield copy that
    /// trips the denylist — end-to-end, not just hand-built insights.
    func testEngineProducedInsightsProduceCleanCopy() throws {
        let cal = RecoveryFixtures.utc
        let fixtures: [(String, [PuffEntry], [Craving], Date)] = [
            ("empty", [], [], RecoveryFixtures.now(day: 13)),
            ("sparse", RecoveryFixtures.dailyPuffs(count: 5, hour: 16), [], RecoveryFixtures.now(day: 20)),
            ("window",
             RecoveryFixtures.dailyPuffs(count: 12, hour: 16) + RecoveryFixtures.dailyPuffs(count: 3, hour: 8),
             [], RecoveryFixtures.now(day: 13)),
        ]
        for (label, puffs, cravings, now) in fixtures {
            let insight = RecoveryEngine.insight(puffs: puffs, cravings: cravings, now: now, calendar: cal)
            for mode in PresentationMode.allCases {
                for text in allStrings(for: insight, mode: mode) {
                    let lower = text.lowercased()
                    for banned in denylist {
                        XCTAssertFalse(lower.contains(banned), "[\(label)/\(mode)] forbidden '\(banned)': \(text)")
                    }
                }
            }
        }
    }
}
