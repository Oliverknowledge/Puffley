import Foundation

/// The immutable DTO graph produced by an export — the single source of truth
/// for both the JSON file (one encoded `ExportBundle`) and the CSV files (one
/// flat file per list entity). Pure `Codable` value types with **no SwiftData
/// import anywhere under `Puffley/Export/`** (contract §1, purity gate).
///
/// Mirrors the actually-persisted entities (contract §0): the onboarding
/// `profile`, `puffs`, `cravings`, and `dailyTargets`. There is no `session`
/// entity — vape sessions were never built.
///
/// See `docs/phase-7-api-contract.md` §2.
public struct ExportBundle: Codable, Equatable, Sendable {

    /// The taper plan captured at onboarding. `anchorValue` is the baseline;
    /// `weeklyReductionRate` encodes the chosen pace (0.05/0.10/0.15).
    public struct Profile: Codable, Equatable, Sendable {
        public let anchorValue: Double
        public let anchorDate: Date
        public let weeklyReductionRate: Double
        public let floorTarget: Int
        public let onboardingComplete: Bool

        public init(anchorValue: Double, anchorDate: Date, weeklyReductionRate: Double,
                    floorTarget: Int, onboardingComplete: Bool) {
            self.anchorValue = anchorValue
            self.anchorDate = anchorDate
            self.weeklyReductionRate = weeklyReductionRate
            self.floorTarget = floorTarget
            self.onboardingComplete = onboardingComplete
        }
    }

    public struct Puff: Codable, Equatable, Sendable {
        public let id: UUID
        public let timestamp: Date
        public let count: Int
        public let isEstimate: Bool

        public init(id: UUID, timestamp: Date, count: Int, isEstimate: Bool) {
            self.id = id
            self.timestamp = timestamp
            self.count = count
            self.isEstimate = isEstimate
        }
    }

    public struct Craving: Codable, Equatable, Sendable {
        public let id: UUID
        public let timestamp: Date
        public let delayMinutes: Int
        public let startedAt: Date
        public let endedAt: Date?
        public let outcome: String?   // "resisted" | "gaveIn" | nil

        public init(id: UUID, timestamp: Date, delayMinutes: Int,
                    startedAt: Date, endedAt: Date?, outcome: String?) {
            self.id = id
            self.timestamp = timestamp
            self.delayMinutes = delayMinutes
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.outcome = outcome
        }
    }

    public struct DailyTarget: Codable, Equatable, Sendable {
        public let date: Date
        public let value: Int
        public let source: String     // DailyTargetSource.rawValue

        public init(date: Date, value: Int, source: String) {
            self.date = date
            self.value = value
            self.source = source
        }
    }

    public let schemaVersion: Int
    public let exportedAt: Date
    public let profile: Profile?
    public let puffs: [Puff]
    public let cravings: [Craving]
    public let dailyTargets: [DailyTarget]

    public init(schemaVersion: Int = 1, exportedAt: Date, profile: Profile?,
                puffs: [Puff], cravings: [Craving], dailyTargets: [DailyTarget]) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.profile = profile
        self.puffs = puffs
        self.cravings = cravings
        self.dailyTargets = dailyTargets
    }
}
