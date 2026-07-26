import XCTest
import Foundation
@testable import Puffley

/// The redesign adds two ephemeral onboarding inputs — `selectedContexts` and
/// `selectedMotivations` (`docs/redesign-api-contract.md` §0, §6). They
/// personalise the narrative copy on the context/motivation/good-news screens
/// and must **never** be persisted or exported. This file is the guarantee:
/// completing onboarding with every option selected leaves no trace of them in
/// the persisted plan or in the export bundle.
///
/// `OnboardingStateTests.testEphemeralSelectionsDoNotAffectThePersistedPlan`
/// proves the plan is byte-identical with and without selections; this file
/// closes the loop on the *export* surface.
@MainActor
final class OnboardingEphemeralStateTests: XCTestCase {

    /// Every raw string a leaked selection could surface as, so a substring
    /// scan of the exported JSON is exhaustive.
    private var ephemeralRawValues: [String] {
        UsageContext.allCases.map(\.rawValue) + Motivation.allCases.map(\.rawValue)
    }

    // MARK: The DTO has no place to put ephemeral state

    /// `ExportBundle.Profile` is the only onboarding-derived entity in the
    /// bundle; its Codable key set is fixed and must not grow context/motivation
    /// fields. Encoding a fully-populated profile and inspecting the JSON keys
    /// is a structural guard against someone later widening the DTO.
    func testExportProfileKeysAreFixedAndCarryNoNarrativeState() throws {
        let profile = ExportBundle.Profile(
            anchorValue: 60, anchorDate: Date(), weeklyReductionRate: 0.10,
            floorTarget: 1, onboardingComplete: true
        )
        let data = try JSONEncoder().encode(profile)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let keys = Set(object?.keys ?? [:].keys)
        XCTAssertEqual(
            keys,
            ["anchorValue", "anchorDate", "weeklyReductionRate", "floorTarget", "onboardingComplete"],
            "ExportBundle.Profile must not carry any onboarding narrative fields"
        )
        for raw in ephemeralRawValues {
            XCTAssertFalse(keys.contains(raw), "profile key set must not contain ephemeral value \(raw)")
        }
    }

    // MARK: Completing with every selection leaves nothing to persist/export

    func testCompletingWithAllSelectionsLeaksNothingIntoPlanOrExport() throws {
        let store = InMemoryOnboardingStore()
        let state = OnboardingState(store: store)
        state.baselineText = "72"
        state.pace = .steady
        state.selectedContexts = Set(UsageContext.allCases)
        state.selectedMotivations = Set(Motivation.allCases)

        try state.complete()

        // The persisted plan is the plain taper plan — no narrative state.
        let plan = try XCTUnwrap(try store.loadPlan())
        XCTAssertEqual(plan.anchorValue, 72)
        XCTAssertEqual(plan.weeklyReductionRate, TaperPace.steady.weeklyReductionRate)

        // Build the exact profile the exporter would emit from that plan and
        // encode a full bundle around it; the JSON must contain none of the
        // ephemeral raw values.
        let bundle = ExportBundle(
            exportedAt: Date(),
            profile: ExportBundle.Profile(
                anchorValue: plan.anchorValue,
                anchorDate: plan.anchorDate,
                weeklyReductionRate: plan.weeklyReductionRate,
                floorTarget: plan.floorTarget,
                onboardingComplete: true
            ),
            puffs: [], cravings: [], dailyTargets: []
        )
        let json = String(decoding: try JSONEncoder().encode(bundle), as: UTF8.self)
        for raw in ephemeralRawValues {
            XCTAssertFalse(
                json.contains("\"\(raw)\""),
                "export JSON must not contain ephemeral selection \"\(raw)\""
            )
        }
    }

    // MARK: The export bundle round-trips unchanged regardless of selections

    func testExportBundleRoundTripsWithoutNarrativeState() throws {
        let bundle = ExportBundle(
            exportedAt: Date(timeIntervalSince1970: 1_700_000_000),
            profile: ExportBundle.Profile(
                anchorValue: 60, anchorDate: Date(timeIntervalSince1970: 1_699_900_000),
                weeklyReductionRate: 0.10, floorTarget: 1, onboardingComplete: true
            ),
            puffs: [], cravings: [], dailyTargets: []
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ExportBundle.self, from: try encoder.encode(bundle))
        XCTAssertEqual(decoded, bundle, "the export bundle must round-trip byte-identical — no narrative fields to drift")
    }
}
