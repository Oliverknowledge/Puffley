import Foundation

/// Assembles the export DTO graph from the pure store protocols and writes the
/// JSON + CSV files. **No SwiftData / UIKit / SwiftUI** — reads only the pure
/// `*Store` protocols (contract §1, §4).
///
/// See `docs/phase-7-api-contract.md` §2–§4.
public struct ExportService: Sendable {
    private let onboardingStore: OnboardingStore
    private let puffStore: PuffStore
    private let targetStore: DailyTargetStore
    private let cravingStore: CravingStore
    private let clock: @Sendable () -> Date

    public init(onboardingStore: OnboardingStore, puffStore: PuffStore,
                targetStore: DailyTargetStore, cravingStore: CravingStore,
                clock: @escaping @Sendable () -> Date = Date.init) {
        self.onboardingStore = onboardingStore
        self.puffStore = puffStore
        self.targetStore = targetStore
        self.cravingStore = cravingStore
        self.clock = clock
    }

    /// Reads all four stores and assembles the immutable DTO graph (contract §4).
    public func buildBundle() throws -> ExportBundle {
        let onboardingComplete = try onboardingStore.loadIsComplete()
        let profile: ExportBundle.Profile? = try onboardingStore.loadPlan().map { plan in
            ExportBundle.Profile(
                anchorValue: plan.anchorValue,
                anchorDate: plan.anchorDate,
                weeklyReductionRate: plan.weeklyReductionRate,
                floorTarget: plan.floorTarget,
                onboardingComplete: onboardingComplete
            )
        }

        let puffs = try puffStore.allEntries()
            .sorted { $0.timestamp < $1.timestamp }
            .map { ExportBundle.Puff(id: $0.id, timestamp: $0.timestamp, count: $0.count, isEstimate: $0.isEstimate) }

        let cravings = try cravingStore.all()
            .sorted { $0.timestamp < $1.timestamp }
            .map { craving in
                ExportBundle.Craving(
                    id: craving.id,
                    timestamp: craving.timestamp,
                    delayMinutes: craving.delayMinutes,
                    startedAt: craving.startedAt,
                    endedAt: craving.endedAt,
                    outcome: craving.outcome?.rawValue
                )
            }

        let dailyTargets = try targetStore.records()
            .sorted { $0.date < $1.date }
            .map { ExportBundle.DailyTarget(date: $0.date, value: $0.value, source: $0.source.rawValue) }

        return ExportBundle(
            exportedAt: clock(),
            profile: profile,
            puffs: puffs,
            cravings: cravings,
            dailyTargets: dailyTargets
        )
    }

    /// Writes `puffley-export.json` (one ExportBundle) into `directory`; returns its URL.
    public func writeJSON(into directory: URL) throws -> URL {
        let data = try JSONExporter.encode(buildBundle())
        let url = directory.appendingPathComponent("puffley-export.json")
        try data.write(to: url)
        return url
    }

    /// Writes the four CSV files into `directory`; returns their URLs in the
    /// order [profile.csv, puffs.csv, cravings.csv, daily_targets.csv].
    public func writeCSVs(into directory: URL) throws -> [URL] {
        let bundle = try buildBundle()
        let files: [(name: String, text: String)] = [
            ("profile.csv", CSVExporter.profileCSV(bundle.profile)),
            ("puffs.csv", CSVExporter.puffsCSV(bundle.puffs)),
            ("cravings.csv", CSVExporter.cravingsCSV(bundle.cravings)),
            ("daily_targets.csv", CSVExporter.dailyTargetsCSV(bundle.dailyTargets)),
        ]
        return try files.map { file in
            let url = directory.appendingPathComponent(file.name)
            try Data(file.text.utf8).write(to: url)
            return url
        }
    }

    /// Creates a fresh unique temp directory, writes the JSON file and the four
    /// CSV files into it, and returns all five URLs (JSON first). Both formats
    /// are offered through the same share sheet (R-6).
    public func exportAll() throws -> [URL] {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("puffley-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try [writeJSON(into: dir)] + writeCSVs(into: dir)
    }
}
