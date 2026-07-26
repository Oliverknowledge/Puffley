import Foundation
import SwiftData

/// The SwiftData record behind the imported Continuity Plan. All fields defaulted,
/// no relationships, no `@Attribute(.unique)` — same CloudKit-safe shape as
/// `ClinicalQuestionModel`.
///
/// **The plan is stored as the JSON that was imported, not as unpacked columns.**
/// Reading it therefore runs the same `ContinuityPlanDecoder` a scan does, so a row
/// written by an older build that no longer validates degrades to "no plan" instead
/// of to a half-understood one. Uniqueness is enforced by the store, which keeps
/// exactly one row.
@Model
public final class ContinuityPlanModel {
    public var planId: String = ""
    public var json: Data = Data()
    public var importedAt: Date = Date.distantPast

    public init(planId: String = "", json: Data = Data(), importedAt: Date = .distantPast) {
        self.planId = planId
        self.json = json
        self.importedAt = importedAt
    }
}

/// Real persistence for the one active Continuity Plan, in its own
/// `ModelContainer`/file — a clinician's delegation is kept apart from craving
/// history, and clearing it touches nothing else. Each call opens its own
/// `ModelContext` against the shared, `Sendable` container, matching
/// `SwiftDataClinicalQuestionStore`.
public final class SwiftDataContinuityPlanStore: ContinuityPlanStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([ContinuityPlanModel.self])
        let storeURL = SharedStore.url(for: "ContinuityPlan.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func currentPlan() throws -> ContinuityPlan? {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<ContinuityPlanModel>(
            sortBy: [SortDescriptor(\.importedAt, order: .reverse)])
        guard let row = try context.fetch(descriptor).first else { return nil }
        return try? ContinuityPlanDecoder.decode(row.json)
    }

    /// One active plan. Every existing row is deleted first, so re-importing the
    /// same `planId` replaces rather than duplicates — and so does importing a
    /// different one: two clinicians' plans could contradict each other, and there
    /// is no rule that could pick between them.
    public func replace(with plan: ContinuityPlan) throws {
        let json = try JSONEncoder().encode(plan)
        let context = ModelContext(container)
        for existing in try context.fetch(FetchDescriptor<ContinuityPlanModel>()) {
            context.delete(existing)
        }
        context.insert(ContinuityPlanModel(planId: plan.planId, json: json, importedAt: Date()))
        try context.save()
    }

    public func removePlan() throws {
        let context = ModelContext(container)
        for existing in try context.fetch(FetchDescriptor<ContinuityPlanModel>()) {
            context.delete(existing)
        }
        try context.save()
    }
}

/// The plan the refusal copy and the input screen read when nobody injects a store.
///
/// A process-wide default for the same reason as `DefaultClinicalQuestionStore`: the
/// medication boundary has to behave identically on every path into the providers,
/// including the ones the app wires up itself. Falls back to in-memory — a store
/// that will not open means no plan, which means standalone Puffley.
public enum DefaultContinuityPlanStore {
    public static let shared: ContinuityPlanStore = {
        // A plan changes what Puffley *says*. The unit-test host shares this app's
        // container, so a `-importPlanFixture` demo run would otherwise leave a
        // clinician's name sitting in the copy the suite asserts on. Tests get a
        // clean store and inject their own; nothing else is different.
        guard !isRunningTests, let container = try? SwiftDataContinuityPlanStore.makeDefaultContainer() else {
            return InMemoryContinuityPlanStore()
        }
        let store = SwiftDataContinuityPlanStore(container: container)
        #if DEBUG
        // `-importPlanFixture` / `-clearPlan`, applied here so the demo needs no
        // wiring in the app entry point.
        ContinuityPlanFixture.applyLaunchArguments(to: store)
        #endif
        return store
    }()

    /// The active plan, or `nil`. The default argument of every plan-aware call.
    public static func activePlan(now: Date = Date()) -> ContinuityPlan? {
        shared.activePlan(now: now)
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}
