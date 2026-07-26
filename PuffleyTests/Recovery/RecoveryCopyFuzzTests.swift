import XCTest
@testable import Puffley

/// Agent C — adversarial fuzz of the copy layer (contract §3b, §4, §12). Copy is
/// the surface where an unsupported causal / improvement claim would leak to the
/// user. This generates a large randomized matrix of insights × modes and scans
/// EVERY produced string against a broad denylist, and separately asserts copy
/// never fabricates a number that isn't in the insight's evidence/window.
final class RecoveryCopyFuzzTests: XCTestCase {

    private var rng = SeededRNG(seed: 0xD15EA5E)

    private func randomWindow() -> RiskWindow {
        let start = [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22].randomElement(using: &rng)!
        let c1 = Int.random(in: 4...80, using: &rng)
        let c2 = Int.random(in: 0...c1, using: &rng)
        return RiskWindow(startHour: start, endHour: start + 2,
                          eventCount: c1, distinctDays: Int.random(in: 3...30, using: &rng),
                          runnerUpCount: c2)
    }

    private func randomComparison() -> PreparednessComparison? {
        if Bool.random(using: &rng) { return nil }
        let pt = Int.random(in: 5...40, using: &rng)
        let ut = Int.random(in: 5...40, using: &rng)
        return PreparednessComparison(preparedResisted: Int.random(in: 0...pt, using: &rng),
                                      preparedTotal: pt,
                                      unpreparedResisted: Int.random(in: 0...ut, using: &rng),
                                      unpreparedTotal: ut)
    }

    private func randomInsight() -> RecoveryInsight {
        let states: [DataState] = [.empty, .sparse, .sufficient]
        let consistencies: [LoggingConsistency] = [.unknown, .stable, .unstable]
        let confidences: [InsightConfidence] = [.insufficient, .tentative, .established]
        let hasWindow = Bool.random(using: &rng)
        let window = hasWindow ? randomWindow() : nil
        let total = Int.random(in: 0...120, using: &rng)
        let evidence = InsightEvidence(totalEvents: total,
                                       observationSpanDays: Int.random(in: 0...60, using: &rng),
                                       loggedDays: Int.random(in: 0...60, using: &rng),
                                       bucketCounts: (0..<12).map { _ in Int.random(in: 0...30, using: &rng) },
                                       bucketHours: 2)
        return RecoveryInsight(riskWindow: window,
                               confidence: confidences.randomElement(using: &rng)!,
                               loggingConsistency: consistencies.randomElement(using: &rng)!,
                               dataState: states.randomElement(using: &rng)!,
                               comparison: randomComparison(),
                               evidence: evidence)
    }

    func testFuzzedCopyNeverEmitsForbiddenLanguage() {
        var scanned = 0
        for _ in 0..<600 {
            let insight = randomInsight()
            for mode in PresentationMode.allCases {
                let strings = [
                    RecoveryCopy.headline(insight, mode: mode),
                    RecoveryCopy.evidenceLine(insight, mode: mode),
                    RecoveryCopy.learningState(insight, mode: mode),
                    RecoveryCopy.accessibilitySummary(insight, mode: mode),
                    RecoveryCopy.comparisonLine(insight.comparison),
                    RecoveryCopy.offerPrompt(minutes: [2, 5, 10, 15].randomElement(using: &rng)!, mode: mode),
                ]
                for s in strings {
                    scanned += 1
                    let lower = s.lowercased()
                    for banned in RecoveryDenylist.terms {
                        XCTAssertFalse(lower.contains(banned),
                                       "Copy leaked forbidden '\(banned)' in \(mode): \"\(s)\"")
                    }
                }
            }
        }
        XCTAssertGreaterThan(scanned, 5000, "the fuzz must genuinely exercise the copy layer")
    }

    // MARK: - Minimal mode is a hard opt-out (contract §4)

    func testMinimalModeAlwaysEmitsEmptyCopy() {
        for _ in 0..<200 {
            let insight = randomInsight()
            XCTAssertEqual(RecoveryCopy.headline(insight, mode: .minimal), "")
            XCTAssertEqual(RecoveryCopy.evidenceLine(insight, mode: .minimal), "")
            XCTAssertEqual(RecoveryCopy.learningState(insight, mode: .minimal), "")
            XCTAssertEqual(RecoveryCopy.accessibilitySummary(insight, mode: .minimal), "")
            XCTAssertEqual(RecoveryCopy.offerPrompt(minutes: 5, mode: .minimal), "")
        }
    }

    // MARK: - Copy never fabricates a number absent from the evidence/window

    func testCopyNumbersComeOnlyFromEvidence() {
        for _ in 0..<300 {
            let insight = randomInsight()
            guard let window = insight.riskWindow else { continue }
            let line = RecoveryCopy.evidenceLine(insight, mode: .factual)
            guard !line.isEmpty else { continue }
            let numbers = Self.integers(in: line)
            // The evidence line now cites the window's own event count and its
            // distinct days (claude-planner-api-contract §10 disambiguation) —
            // never the observation span.
            let allowed: Set<Int> = [window.eventCount, window.distinctDays]
            for n in numbers {
                XCTAssertTrue(allowed.contains(n),
                              "evidence line surfaced \(n), not in \(allowed): \"\(line)\"")
            }
        }
    }

    func testComparisonLineOnlyShowsItsFourNumbers() {
        for _ in 0..<300 {
            guard let c = randomComparison() else { continue }
            let line = RecoveryCopy.comparisonLine(c)
            let numbers = Self.integers(in: line)
            let allowed: Set<Int> = [c.preparedResisted, c.preparedTotal, c.unpreparedResisted, c.unpreparedTotal]
            for n in numbers {
                XCTAssertTrue(allowed.contains(n), "comparison surfaced \(n) not in \(allowed): \"\(line)\"")
            }
        }
    }

    private static func integers(in text: String) -> [Int] {
        text.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { $0.isEmpty ? nil : Int($0) }
    }
}
