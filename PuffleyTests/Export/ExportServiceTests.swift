import XCTest
@testable import Puffley

/// End-to-end `ExportService` behaviour (`docs/phase-7-api-contract.md` §2, §4,
/// acceptance §7.4): seed the four in-memory stores, then assert `buildBundle()`
/// maps every entity (counts, ascending sort, `outcome`/`source` rawValues,
/// profile derivation), and that `writeJSON`/`writeCSVs`/`exportAll()` create
/// the expected files on disk and that the written JSON decodes back `==` the
/// built bundle.
///
/// A fixed `clock` is injected so `buildBundle()` is deterministic and its
/// `exportedAt` matches the JSON written to disk.
final class ExportServiceTests: XCTestCase {

    private let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

    // Distinct whole-second days, seeded out of order to prove the sort.
    private let day1 = Date(timeIntervalSince1970: 1_600_000_000)
    private let day2 = Date(timeIntervalSince1970: 1_600_086_400)
    private let day3 = Date(timeIntervalSince1970: 1_600_172_800)

    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("export-service-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: scratch)
    }

    // MARK: - Seeding

    /// Builds a service over freshly-seeded in-memory stores. Returns the
    /// service plus the stores so individual tests can reason about inputs.
    private func makeSeededService(withPlan: Bool) throws -> ExportService {
        let onboarding = InMemoryOnboardingStore()
        if withPlan {
            let plan = TaperPlan(anchorValue: 40, anchorDate: day1,
                                 weeklyReductionRate: 0.10, floorTarget: 5)
            try onboarding.save(plan: plan, baseline: 40, pace: .steady)
            try onboarding.markComplete()
        }

        let puffStore = InMemoryPuffStore()
        // Appended newest-first to prove ascending-by-timestamp sorting.
        try puffStore.append(PuffEntry(timestamp: day3, count: 5, isEstimate: true))
        try puffStore.append(PuffEntry(timestamp: day1, count: 1, isEstimate: false))

        let cravingStore = InMemoryCravingStore()
        try cravingStore.append(Craving(timestamp: day3, delayMinutes: 2, startedAt: day3,
                                        endedAt: day3.addingTimeInterval(120), outcome: .gaveIn))
        try cravingStore.append(Craving(timestamp: day1, delayMinutes: 5, startedAt: day1,
                                        endedAt: nil, outcome: nil))           // open craving
        try cravingStore.append(Craving(timestamp: day2, delayMinutes: 10, startedAt: day2,
                                        endedAt: day2.addingTimeInterval(600), outcome: .resisted))

        let targetStore = InMemoryDailyTargetStore()
        try targetStore.upsert(DailyTargetRecord(date: day2, value: 29, source: .reflectionOverride),
                               calendar: .current)
        try targetStore.upsert(DailyTargetRecord(date: day1, value: 30, source: .behaviouralReanchor),
                               calendar: .current)

        let now = fixedNow
        return ExportService(onboardingStore: onboarding, puffStore: puffStore,
                             targetStore: targetStore, cravingStore: cravingStore,
                             clock: { now })
    }

    // MARK: - buildBundle mapping

    func testBuildBundleMapsCountsAndSchemaAndExportedAt() throws {
        let bundle = try makeSeededService(withPlan: true).buildBundle()
        XCTAssertEqual(bundle.schemaVersion, 1)
        XCTAssertEqual(bundle.exportedAt, fixedNow)
        XCTAssertEqual(bundle.puffs.count, 2)
        XCTAssertEqual(bundle.cravings.count, 3)
        XCTAssertEqual(bundle.dailyTargets.count, 2)
    }

    func testBuildBundleSortsAscendingByTimestampAndDate() throws {
        let bundle = try makeSeededService(withPlan: true).buildBundle()
        XCTAssertEqual(bundle.puffs.map(\.timestamp), [day1, day3])
        XCTAssertEqual(bundle.cravings.map(\.timestamp), [day1, day2, day3])
        // The target store normalises each date to `startOfDay`, so assert the
        // ordering (ascending, stable) rather than the raw seeded epochs.
        let targetDates = bundle.dailyTargets.map(\.date)
        XCTAssertEqual(targetDates, targetDates.sorted(), "daily targets are sorted ascending by date")
    }

    func testBuildBundleMapsOutcomeAndSourceRawValues() throws {
        let bundle = try makeSeededService(withPlan: true).buildBundle()
        XCTAssertEqual(bundle.cravings.map(\.outcome), [nil, "resisted", "gaveIn"])
        XCTAssertEqual(bundle.dailyTargets.map(\.source), ["behaviouralReanchor", "reflectionOverride"])
        XCTAssertEqual(bundle.cravings[0].endedAt, nil, "open craving keeps nil endedAt")
    }

    func testBuildBundleDerivesProfileFromPlanAndCompletion() throws {
        let bundle = try makeSeededService(withPlan: true).buildBundle()
        let profile = try XCTUnwrap(bundle.profile)
        XCTAssertEqual(profile.anchorValue, 40)
        XCTAssertEqual(profile.anchorDate, day1)
        XCTAssertEqual(profile.weeklyReductionRate, 0.10)
        XCTAssertEqual(profile.floorTarget, 5)
        XCTAssertTrue(profile.onboardingComplete)
    }

    func testBuildBundleHasNilProfileWhenNoPlan() throws {
        let bundle = try makeSeededService(withPlan: false).buildBundle()
        XCTAssertNil(bundle.profile)
        // The other entities are unaffected by the missing plan.
        XCTAssertEqual(bundle.puffs.count, 2)
        XCTAssertEqual(bundle.cravings.count, 3)
    }

    // MARK: - writeJSON / writeCSVs / exportAll

    func testWriteJSONCreatesFileThatDecodesEqualToBuildBundle() throws {
        let service = try makeSeededService(withPlan: true)
        let url = try service.writeJSON(into: scratch)
        XCTAssertEqual(url.lastPathComponent, "puffley-export.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let decoded = try JSONExporter.decode(Data(contentsOf: url))
        XCTAssertEqual(decoded, try service.buildBundle())
    }

    func testWriteCSVsCreatesTheFourNamedFiles() throws {
        let service = try makeSeededService(withPlan: true)
        let urls = try service.writeCSVs(into: scratch)
        XCTAssertEqual(urls.map(\.lastPathComponent),
                       ["profile.csv", "puffs.csv", "cravings.csv", "daily_targets.csv"])
        for url in urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(url.lastPathComponent) exists")
        }
    }

    func testExportAllReturnsFiveURLsJSONFirstAllOnDisk() throws {
        let service = try makeSeededService(withPlan: true)
        let urls = try service.exportAll()
        XCTAssertEqual(urls.count, 5)
        XCTAssertEqual(urls.map(\.lastPathComponent),
                       ["puffley-export.json", "profile.csv", "puffs.csv", "cravings.csv", "daily_targets.csv"])
        for url in urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(url.lastPathComponent) exists on disk")
        }
    }

    func testExportAllJSONDecodesEqualToBuildBundle() throws {
        let service = try makeSeededService(withPlan: true)
        let urls = try service.exportAll()
        let json = try XCTUnwrap(urls.first { $0.lastPathComponent == "puffley-export.json" })
        let decoded = try JSONExporter.decode(Data(contentsOf: json))
        XCTAssertEqual(decoded, try service.buildBundle())
    }
}
