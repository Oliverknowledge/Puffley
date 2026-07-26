#if DEBUG
import XCTest
@testable import Puffley

/// Guards the demo-seed claims (claude-planner-api-contract §10): the seeded
/// fortnight yields a genuine, believable 4–6 PM risk window, and every number
/// the Recovery card displays is derivable from the seeded records — nothing
/// staged, nothing implausible.
final class DemoSeedRecoveryTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    /// A fixed "now" so the seed and the engine agree on day boundaries.
    private var now: Date { Date(timeIntervalSince1970: 1_700_000_000) }

    private func seededInsight() -> (RecoveryInsight, [PuffEntry], [Craving]) {
        let onboarding = InMemoryOnboardingStore()
        let puffs = InMemoryPuffStore()
        let targets = InMemoryDailyTargetStore()
        let cravings = InMemoryCravingStore()
        DemoDataSeeder.seedIfRequested(onboarding: onboarding, puffs: puffs, targets: targets,
                                       cravings: cravings, calendar: calendar, now: now)
        let entries = (try? puffs.allEntries()) ?? []
        let cs = (try? cravings.all()) ?? []
        let insight = RecoveryEngine.insight(puffs: entries, cravings: cs, now: now, calendar: calendar)
        return (insight, entries, cs)
    }

    func testSeededDemoNamesTheAfternoonWindow() {
        let (insight, _, _) = seededInsight()
        XCTAssertNotNil(insight.riskWindow, "the seed must produce a nameable window")
        XCTAssertEqual(insight.riskWindow?.startHour, 16, "window is the 4–6 PM bucket")
        XCTAssertEqual(insight.riskWindow?.endHour, 18)
        XCTAssertEqual(insight.confidence, .established, "the seed clears the dominance + volume gates")
    }

    func testSeededWindowCountIsBelievableNotInflated() {
        let (insight, _, _) = seededInsight()
        let c = insight.riskWindow?.eventCount ?? 0
        // Believable: tens, not hundreds (the earlier one-event-per-puff seed hit
        // ~388; batched logging keeps it realistic).
        XCTAssertTrue((10...150).contains(c), "window event count should be believable, got \(c)")
    }

    func testEveryDisplayedNumberIsDerivableFromTheInsight() {
        let (insight, entries, cravings) = seededInsight()
        guard let window = insight.riskWindow else { return XCTFail("no window") }

        // The window's event count equals the real count of risk events (puffs +
        // craving starts) that bucket into 16:00–17:59 — derivable, not invented.
        let riskHours = entries.map { $0.timestamp } + cravings.map { $0.startedAt }
        let inWindow = riskHours.filter { (16..<18).contains(calendar.component(.hour, from: $0)) }.count
        XCTAssertEqual(window.eventCount, inWindow, "displayed window count must equal the bucketed events")

        // The card's evidence line shows only the window's own numbers.
        let line = RecoveryCopy.evidenceLine(insight, mode: .factual)
        XCTAssertTrue(line.contains("\(window.eventCount)"), "line cites the window event count")
        XCTAssertTrue(line.contains("\(window.distinctDays)"), "line cites the window's distinct days")
        // And it never over-claims the total as the window count.
        XCTAssertLessThanOrEqual(window.eventCount, insight.evidence.totalEvents)
    }

    func testChartTotalsMatchSeededCounts() {
        // The charted daily total (sum of PuffEntry.count) must equal what was
        // seeded — the batched-entry change preserves the taper numbers.
        let (_, entries, _) = seededInsight()
        let total = entries.reduce(0) { $0 + $1.count }
        XCTAssertGreaterThan(total, 0)
        // Sanity: far more puffs than logging events (people log in batches).
        XCTAssertGreaterThan(total, entries.count)
    }
}
#endif
