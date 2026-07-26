import XCTest
@testable import Puffley

/// The JSON round-trip contract (`docs/phase-7-api-contract.md` §3, acceptance
/// §7.2): `JSONExporter.encode` → `decode` → the result is `==` the source
/// `ExportBundle`, over a fixture that exercises every branch the contract
/// names — estimate puffs (both `isEstimate` values), an open craving (nil
/// `endedAt` AND nil `outcome`), a resisted and a gaveIn craving, every
/// `DailyTargetSource`, a non-nil profile, and the nil-profile bundle.
///
/// **Whole-second dates only.** `JSONEncoder.dateEncodingStrategy = .iso8601`
/// serialises to whole seconds, so every `Date` in the fixtures is built from
/// an integer epoch (`Date(timeIntervalSince1970:)`), never `Date()`/`.now`.
/// `testSubSecondDatesTruncateUnderISO8601` documents why: fractional seconds
/// are lost on encode, which would break an `==` round-trip. That is inherent
/// to ISO-8601, not a product defect.
final class ExportRoundTripTests: XCTestCase {

    // MARK: - Fixtures

    private let sampleProfile = ExportBundle.Profile(
        anchorValue: 42.5,
        anchorDate: Date(timeIntervalSince1970: 1_599_000_000),
        weeklyReductionRate: 0.10,
        floorTarget: 5,
        onboardingComplete: true
    )

    /// Every `DailyTargetSource` case, exercised as a `source` rawValue.
    private let allSources: [DailyTargetSource] = [
        .onboarding, .curveMaterialised, .reflectionConfirm, .reflectionOverride, .behaviouralReanchor,
    ]

    private func makeBundle(profile: ExportBundle.Profile?) -> ExportBundle {
        ExportBundle(
            exportedAt: Date(timeIntervalSince1970: 1_600_000_000),
            profile: profile,
            puffs: [
                ExportBundle.Puff(id: UUID(), timestamp: Date(timeIntervalSince1970: 1_600_000_100),
                                  count: 1, isEstimate: false),
                ExportBundle.Puff(id: UUID(), timestamp: Date(timeIntervalSince1970: 1_600_000_200),
                                  count: 5, isEstimate: true),
            ],
            cravings: [
                // Open craving: nil endedAt AND nil outcome.
                ExportBundle.Craving(id: UUID(), timestamp: Date(timeIntervalSince1970: 1_600_001_000),
                                     delayMinutes: 5, startedAt: Date(timeIntervalSince1970: 1_600_001_000),
                                     endedAt: nil, outcome: nil),
                ExportBundle.Craving(id: UUID(), timestamp: Date(timeIntervalSince1970: 1_600_002_000),
                                     delayMinutes: 10, startedAt: Date(timeIntervalSince1970: 1_600_002_000),
                                     endedAt: Date(timeIntervalSince1970: 1_600_002_600), outcome: "resisted"),
                ExportBundle.Craving(id: UUID(), timestamp: Date(timeIntervalSince1970: 1_600_003_000),
                                     delayMinutes: 2, startedAt: Date(timeIntervalSince1970: 1_600_003_000),
                                     endedAt: Date(timeIntervalSince1970: 1_600_003_120), outcome: "gaveIn"),
            ],
            dailyTargets: allSources.enumerated().map { index, source in
                ExportBundle.DailyTarget(
                    date: Date(timeIntervalSince1970: 1_598_000_000 + Double(index) * 86_400),
                    value: 30 - index,
                    source: source.rawValue
                )
            }
        )
    }

    // MARK: - Round-trip

    func testFullBundleWithProfileRoundTripsEqual() throws {
        let bundle = makeBundle(profile: sampleProfile)
        let decoded = try JSONExporter.decode(JSONExporter.encode(bundle))
        XCTAssertEqual(decoded, bundle)
    }

    func testNilProfileBundleRoundTripsEqual() throws {
        let bundle = makeBundle(profile: nil)
        let decoded = try JSONExporter.decode(JSONExporter.encode(bundle))
        XCTAssertNil(decoded.profile)
        XCTAssertEqual(decoded, bundle)
    }

    /// Guards that the fixture genuinely covers the branches the contract §7.2
    /// requires — a failure here means a later refactor silently dropped
    /// coverage, which the two `==` tests above would not catch.
    func testFixtureExercisesEveryRequiredBranch() {
        let bundle = makeBundle(profile: sampleProfile)
        XCTAssertTrue(bundle.puffs.contains { $0.isEstimate })
        XCTAssertTrue(bundle.puffs.contains { !$0.isEstimate })
        XCTAssertTrue(bundle.cravings.contains { $0.endedAt == nil && $0.outcome == nil })
        XCTAssertTrue(bundle.cravings.contains { $0.outcome == "resisted" })
        XCTAssertTrue(bundle.cravings.contains { $0.outcome == "gaveIn" })
        XCTAssertEqual(Set(bundle.dailyTargets.map(\.source)), Set(allSources.map(\.rawValue)))
    }

    // MARK: - ISO-8601 whole-second behaviour

    /// The load-bearing precondition of the whole suite: a whole-second `Date`
    /// survives encode → decode exactly, so the `==` round-trip holds.
    func testWholeSecondDatesRoundTripExactly() throws {
        let whole = Date(timeIntervalSince1970: 1_600_000_000)
        let bundle = ExportBundle(exportedAt: whole, profile: nil, puffs: [], cravings: [], dailyTargets: [])
        let decoded = try JSONExporter.decode(JSONExporter.encode(bundle))
        XCTAssertEqual(decoded.exportedAt, whole)
        XCTAssertEqual(decoded, bundle)
    }

    /// Documents (not a bug) why fixtures must avoid sub-second dates: ISO-8601
    /// whole-second serialisation drops the fractional part, so a `.now`-based
    /// fixture would fail an `==` round-trip.
    func testSubSecondDatesTruncateUnderISO8601() throws {
        let fractional = Date(timeIntervalSince1970: 1_600_000_000.75)
        let bundle = ExportBundle(exportedAt: fractional, profile: nil, puffs: [], cravings: [], dailyTargets: [])
        let decoded = try JSONExporter.decode(JSONExporter.encode(bundle))

        XCTAssertNotEqual(decoded.exportedAt, fractional, "sub-second precision is expected to be lost")
        XCTAssertEqual(
            decoded.exportedAt.timeIntervalSince1970.truncatingRemainder(dividingBy: 1), 0,
            "decoded date should be an exact whole number of seconds"
        )
        XCTAssertLessThan(abs(decoded.exportedAt.timeIntervalSince(fractional)), 1)
    }
}
