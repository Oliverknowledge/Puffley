import Foundation
import SwiftData

/// The SwiftData record backing the onboarding slice. `import SwiftData`
/// is confined to this directory per the frozen contract — no other file
/// in `Puffley/Domain` or `Puffley/Features/Onboarding` may import it.
///
/// One row exists once onboarding is ever attempted. Every property has a
/// default and there are no relationships, so the model is CloudKit-ready
/// as-is; no `@Attribute(.unique)` is used (Risk 6).
@Model
public final class OnboardingRecord {
    public var anchorValue: Double = 0
    public var anchorDate: Date = Date.distantPast
    public var weeklyReductionRate: Double = 0
    public var floorTarget: Int = 1
    public var baseline: Int = 0
    public var paceRawValue: String = TaperPace.standard.rawValue
    public var isComplete: Bool = false

    public init(
        anchorValue: Double = 0,
        anchorDate: Date = .distantPast,
        weeklyReductionRate: Double = 0,
        floorTarget: Int = 1,
        baseline: Int = 0,
        paceRawValue: String = TaperPace.standard.rawValue,
        isComplete: Bool = false
    ) {
        self.anchorValue = anchorValue
        self.anchorDate = anchorDate
        self.weeklyReductionRate = weeklyReductionRate
        self.floorTarget = floorTarget
        self.baseline = baseline
        self.paceRawValue = paceRawValue
        self.isComplete = isComplete
    }
}

/// Real persistence for `OnboardingStore`. Each call opens its own
/// `ModelContext` against the shared `ModelContainer` rather than holding
/// one — `ModelContext` isn't `Sendable`, and a fresh, function-scoped
/// context per call is what lets this store's own `Sendable` conformance
/// be unconditional (its only stored property is the `Sendable`
/// `ModelContainer`).
public final class SwiftDataOnboardingStore: OnboardingStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([OnboardingRecord.self])
        let configuration = ModelConfiguration(schema: schema)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func loadPlan() throws -> TaperPlan? {
        let context = ModelContext(container)
        guard let record = try fetchRecord(in: context), record.isComplete else { return nil }
        return TaperPlan(
            anchorValue: record.anchorValue,
            anchorDate: record.anchorDate,
            weeklyReductionRate: record.weeklyReductionRate,
            floorTarget: record.floorTarget
        )
    }

    public func save(plan: TaperPlan, baseline: Int, pace: TaperPace) throws {
        let context = ModelContext(container)
        let record: OnboardingRecord
        if let existing = try fetchRecord(in: context) {
            record = existing
        } else {
            record = OnboardingRecord()
            context.insert(record)
        }
        record.anchorValue = plan.anchorValue
        record.anchorDate = plan.anchorDate
        record.weeklyReductionRate = plan.weeklyReductionRate
        record.floorTarget = plan.floorTarget
        record.baseline = baseline
        record.paceRawValue = pace.rawValue
        try context.save()
    }

    public func loadIsComplete() throws -> Bool {
        let context = ModelContext(container)
        return try fetchRecord(in: context)?.isComplete ?? false
    }

    /// Throws `.markCompleteWithoutPlan` rather than silently no-op'ing if
    /// no record exists — this is the guarantee that a crash between
    /// `save` and `markComplete` can never be papered over into a
    /// completed flag with no plan behind it, and it also protects against
    /// out-of-order calls the type system can't catch.
    public func markComplete() throws {
        let context = ModelContext(container)
        guard let record = try fetchRecord(in: context) else {
            throw OnboardingStoreError.markCompleteWithoutPlan
        }
        record.isComplete = true
        try context.save()
    }

    /// Phase 4: overwrites anchor fields only, preserving baseline/pace/
    /// completion. No-op if no plan has been saved.
    public func updatePlan(_ plan: TaperPlan) throws {
        let context = ModelContext(container)
        guard let record = try fetchRecord(in: context) else { return }
        record.anchorValue = plan.anchorValue
        record.anchorDate = plan.anchorDate
        record.weeklyReductionRate = plan.weeklyReductionRate
        record.floorTarget = plan.floorTarget
        try context.save()
    }

    private func fetchRecord(in context: ModelContext) throws -> OnboardingRecord? {
        var descriptor = FetchDescriptor<OnboardingRecord>()
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
