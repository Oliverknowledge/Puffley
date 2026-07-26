import Foundation
import SwiftData

/// The SwiftData record backing a logged craving. All fields are defaulted,
/// there are no relationships, and there is no `@Attribute(.unique)`
/// (CloudKit-safe, Risk 6) — same shape as `PuffEntryModel`.
@Model
public final class CravingModel {
    public var id: UUID = UUID()
    public var timestamp: Date = Date.distantPast
    public var delayMinutes: Int = DelayDuration.standard.minutes
    public var startedAt: Date = Date.distantPast
    public var endedAt: Date?
    public var outcomeRawValue: String?
    /// Defaulted `false` so existing rows migrate cleanly and CloudKit stays
    /// happy (recovery-engine contract §6). Set true only when the delay was
    /// launched from a consented pre-arm.
    public var wasPrepared: Bool = false
    /// Recommendation learning (craving-recommendation contract §6). Kinds are
    /// stored via their stable `code` string; all defaulted for clean migration.
    public var recommendedKindCode: String? = nil
    public var usedKindCode: String? = nil
    public var didEscalate: Bool = false
    /// Understanding trigger (craving-understanding contract §7). Stored via
    /// `rawValue`; defaulted for clean migration. Raw user words are NEVER stored (U6).
    public var triggerCategoryRawValue: String? = nil
    public var triggerSourceRawValue: String = TriggerSource.none.rawValue
    /// Prepared-action follow-through (personal-patterns §2). Defaulted for clean migration.
    public var planFollowThroughRawValue: String = PlanFollowThrough.notApplicable.rawValue

    public init(
        id: UUID = UUID(),
        timestamp: Date = .distantPast,
        delayMinutes: Int = DelayDuration.standard.minutes,
        startedAt: Date = .distantPast,
        endedAt: Date? = nil,
        outcomeRawValue: String? = nil,
        wasPrepared: Bool = false,
        recommendedKindCode: String? = nil,
        usedKindCode: String? = nil,
        didEscalate: Bool = false,
        triggerCategoryRawValue: String? = nil,
        triggerSourceRawValue: String = TriggerSource.none.rawValue,
        planFollowThroughRawValue: String = PlanFollowThrough.notApplicable.rawValue
    ) {
        self.id = id
        self.timestamp = timestamp
        self.delayMinutes = delayMinutes
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.outcomeRawValue = outcomeRawValue
        self.wasPrepared = wasPrepared
        self.recommendedKindCode = recommendedKindCode
        self.usedKindCode = usedKindCode
        self.didEscalate = didEscalate
        self.triggerCategoryRawValue = triggerCategoryRawValue
        self.triggerSourceRawValue = triggerSourceRawValue
        self.planFollowThroughRawValue = planFollowThroughRawValue
    }

    public var asCraving: Craving {
        Craving(id: id, timestamp: timestamp, delayMinutes: delayMinutes, startedAt: startedAt,
                endedAt: endedAt, outcome: outcomeRawValue.flatMap(CravingOutcome.init(rawValue:)),
                wasPrepared: wasPrepared,
                recommendedKind: recommendedKindCode.flatMap(InterventionKind.init(code:)),
                usedKind: usedKindCode.flatMap(InterventionKind.init(code:)),
                didEscalate: didEscalate,
                triggerCategory: triggerCategoryRawValue.flatMap(CravingTrigger.init(rawValue:)),
                triggerSource: TriggerSource(rawValue: triggerSourceRawValue) ?? .none,
                planFollowThrough: PlanFollowThrough(rawValue: planFollowThroughRawValue) ?? .notApplicable)
    }

    public func apply(_ craving: Craving) {
        timestamp = craving.timestamp
        delayMinutes = craving.delayMinutes
        startedAt = craving.startedAt
        endedAt = craving.endedAt
        outcomeRawValue = craving.outcome?.rawValue
        wasPrepared = craving.wasPrepared
        recommendedKindCode = craving.recommendedKind?.code
        usedKindCode = craving.usedKind?.code
        didEscalate = craving.didEscalate
        triggerCategoryRawValue = craving.triggerCategory?.rawValue
        triggerSourceRawValue = craving.triggerSource.rawValue
        planFollowThroughRawValue = craving.planFollowThrough.rawValue
    }
}

/// Single-row record for the last-used delay duration (rule 7). A tiny,
/// separate `@Model` rather than a field on `CravingModel` — the value
/// outlives any individual craving and must persist even before the first
/// one is ever logged.
@Model
public final class CravingSettingsRecord {
    public var lastUsedDurationRawValue: Int?

    public init(lastUsedDurationRawValue: Int? = nil) {
        self.lastUsedDurationRawValue = lastUsedDurationRawValue
    }
}

/// Real persistence for `CravingStore`, in its own `ModelContainer`/file —
/// independent of every other feature's container (contract). Each call
/// opens its own `ModelContext` against the shared, `Sendable`
/// `ModelContainer` rather than holding one, matching `SwiftDataPuffStore`.
public final class SwiftDataCravingStore: CravingStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    /// Its own store file, separate from every other feature's, so
    /// containers never contend over the same underlying database.
    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([CravingModel.self, CravingSettingsRecord.self])
        let storeURL = SharedStore.url(for: "Cravings.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func append(_ craving: Craving) throws {
        let context = ModelContext(container)
        let model = CravingModel()
        model.id = craving.id
        model.apply(craving)
        context.insert(model)
        try context.save()
    }

    public func update(_ craving: Craving) throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<CravingModel>()
        guard let model = try context.fetch(descriptor).first(where: { $0.id == craving.id }) else { return }
        model.apply(craving)
        try context.save()
    }

    public func all() throws -> [Craving] {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<CravingModel>()
        return try context.fetch(descriptor).map(\.asCraving)
    }

    public func lastUsedDuration() throws -> DelayDuration? {
        let context = ModelContext(container)
        guard let raw = try fetchSettings(in: context).lastUsedDurationRawValue else { return nil }
        return DelayDuration(rawValue: raw)
    }

    public func setLastUsedDuration(_ duration: DelayDuration) throws {
        let context = ModelContext(container)
        let record = try fetchSettings(in: context)
        record.lastUsedDurationRawValue = duration.rawValue
        try context.save()
    }

    /// Fetches the single settings row, inserting it on first use. Mirrors
    /// `SwiftDataOnboardingStore.fetchRecord` — one row, no uniqueness
    /// constraint needed since only this store ever writes it.
    private func fetchSettings(in context: ModelContext) throws -> CravingSettingsRecord {
        var descriptor = FetchDescriptor<CravingSettingsRecord>()
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first { return existing }
        let record = CravingSettingsRecord()
        context.insert(record)
        return record
    }
}
