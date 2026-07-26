import XCTest
@testable import Puffley

/// §6 — the descriptive prepared-vs-unprepared comparison. Split resolved
/// cravings (`outcome != nil`) by `wasPrepared`; count `.resisted` vs total per
/// arm; return `nil` when EITHER arm has fewer than `minComparisonSamples` (5).
final class RecoveryPreparednessTests: XCTestCase {

    private let cal = RecoveryFixtures.utc

    private func cravings(prepared: Bool, resolved: Int, resisted: Int, unresolved: Int = 0) -> [Craving] {
        let hour = prepared ? 16 : 8
        var out: [Craving] = (0..<resolved).map {
            RecoveryFixtures.craving(day: $0 % 14, hour: hour,
                                     outcome: $0 < resisted ? .resisted : .gaveIn, wasPrepared: prepared)
        }
        out += (0..<unresolved).map {
            RecoveryFixtures.craving(day: $0 % 14, hour: hour, outcome: nil, wasPrepared: prepared)
        }
        return out
    }

    func testNilWhenPreparedArmBelowFloor() throws {
        let all = cravings(prepared: true, resolved: 4, resisted: 3)
            + cravings(prepared: false, resolved: 10, resisted: 5)
        XCTAssertNil(RecoveryEngine.preparedness(cravings: all, calendar: cal),
                     "prepared arm has 4 < 5 samples → nil")
    }

    func testNilWhenUnpreparedArmBelowFloor() throws {
        let all = cravings(prepared: true, resolved: 6, resisted: 4)
            + cravings(prepared: false, resolved: 4, resisted: 2)
        XCTAssertNil(RecoveryEngine.preparedness(cravings: all, calendar: cal),
                     "unprepared arm has 4 < 5 samples → nil")
    }

    func testCountsWhenBothArmsClearTheFloor() throws {
        let all = cravings(prepared: true, resolved: 8, resisted: 6)
            + cravings(prepared: false, resolved: 20, resisted: 9)
        let comparison = RecoveryEngine.preparedness(cravings: all, calendar: cal)
        XCTAssertEqual(comparison,
                       PreparednessComparison(preparedResisted: 6, preparedTotal: 8,
                                              unpreparedResisted: 9, unpreparedTotal: 20))
    }

    func testUnresolvedCravingsAreExcludedFromBothArms() throws {
        // 5 resolved + extra nil-outcome cravings in each arm; the nils never count.
        let all = cravings(prepared: true, resolved: 5, resisted: 3, unresolved: 2)
            + cravings(prepared: false, resolved: 5, resisted: 2, unresolved: 3)
        let comparison = RecoveryEngine.preparedness(cravings: all, calendar: cal)
        XCTAssertEqual(comparison,
                       PreparednessComparison(preparedResisted: 3, preparedTotal: 5,
                                              unpreparedResisted: 2, unpreparedTotal: 5),
                       "outcome == nil is excluded from totals and resisted counts")
    }

    func testEmptyCravingsYieldNil() throws {
        XCTAssertNil(RecoveryEngine.preparedness(cravings: [], calendar: cal))
    }
}
