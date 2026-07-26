import Foundation
import SwiftData

/// The SwiftData record backing `DailyTargetRecord`. `import SwiftData` is
/// confined to this file within `Features/Reflection` per the frozen
/// contract (integration gate #3) — `Domain/`, `Features/Reflection/State`
/// and `Features/Reflection/Views` never import it.
///
/// Every property is defaulted and there are no relationships, so the
/// model is CloudKit-ready as-is; no `@Attribute(.unique)` is used (same
/// rationale as `OnboardingRecord`, Risk 6). The source is stored as its
/// raw `String` rather than the enum directly — SwiftData models don't
/// require `Codable` conformance on stored enums, but keeping the stored
/// type primitive avoids coupling the schema to `DailyTargetSource`'s
/// exact representation.
@Model
public final class DailyTargetRecordModel {
    public var id: UUID = UUID()
    public var date: Date = Date.distantPast
    public var value: Int = 0
    public var sourceRawValue: String = DailyTargetSource.curveMaterialised.rawValue

    public init(
        id: UUID = UUID(),
        date: Date = .distantPast,
        value: Int = 0,
        sourceRawValue: String = DailyTargetSource.curveMaterialised.rawValue
    ) {
        self.id = id
        self.date = date
        self.value = value
        self.sourceRawValue = sourceRawValue
    }
}

/// Real persistence for `DailyTargetStore`. Owns its own container/file,
/// separate from `SwiftDataOnboardingStore` and `SwiftDataPuffStore` — the
/// three persistence surfaces this app writes to are independent SwiftData
/// stacks, none sharing a schema with another (contract B2).
///
/// Each call opens its own `ModelContext` against the shared
/// `ModelContainer`, matching `SwiftDataOnboardingStore`'s rationale: a
/// fresh, function-scoped context per call is what lets this store's own
/// `Sendable` conformance be unconditional.
public final class SwiftDataDailyTargetStore: DailyTargetStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([DailyTargetRecordModel.self])
        // Its own store file. Without an explicit URL this shares `default.store`
        // with `SwiftDataOnboardingStore`, and two live ModelContainers on one
        // SQLite file collide (NSCocoaError 256) — which breaks the real
        // onboarded→Today path, where both stores are retained at once.
        let storeURL = SharedStore.url(for: "DailyTargets.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func records() throws -> [DailyTargetRecord] {
        let context = ModelContext(container)
        return try context.fetch(FetchDescriptor<DailyTargetRecordModel>()).map(Self.record(from:))
    }

    public func record(onDayOf date: Date, calendar: Calendar) throws -> DailyTargetRecord? {
        let day = calendar.startOfDay(for: date)
        let context = ModelContext(container)
        let models = try context.fetch(FetchDescriptor<DailyTargetRecordModel>())
        return models.first { calendar.startOfDay(for: $0.date) == day }.map(Self.record(from:))
    }

    /// One row per calendar day. A `.curveMaterialised` row already present
    /// for the day is left untouched — see the protocol-level doc comment.
    public func upsert(_ record: DailyTargetRecord, calendar: Calendar) throws {
        let day = calendar.startOfDay(for: record.date)
        let context = ModelContext(container)
        let models = try context.fetch(FetchDescriptor<DailyTargetRecordModel>())
        if let existing = models.first(where: { calendar.startOfDay(for: $0.date) == day }) {
            guard existing.sourceRawValue != DailyTargetSource.curveMaterialised.rawValue else {
                return
            }
            existing.date = day
            existing.value = record.value
            existing.sourceRawValue = record.source.rawValue
        } else {
            context.insert(DailyTargetRecordModel(id: record.id, date: day, value: record.value,
                                                   sourceRawValue: record.source.rawValue))
        }
        try context.save()
    }

    public func reflectionDone(onDayOf date: Date, calendar: Calendar) throws -> Bool {
        let next = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: date) ?? date)
        let context = ModelContext(container)
        let models = try context.fetch(FetchDescriptor<DailyTargetRecordModel>())
        return models.contains {
            calendar.startOfDay(for: $0.date) == next &&
                ($0.sourceRawValue == DailyTargetSource.reflectionConfirm.rawValue ||
                 $0.sourceRawValue == DailyTargetSource.reflectionOverride.rawValue)
        }
    }

    private static func record(from model: DailyTargetRecordModel) -> DailyTargetRecord {
        // A raw value that doesn't match a current `DailyTargetSource` case
        // would mean a schema migration bug, not a state this store can
        // recover correctly from. Falling back to `.curveMaterialised` is
        // the conservative choice — it can never be mistaken for a
        // reflection or behavioural record `reflectionDone`/rule 4 rely on.
        let source = DailyTargetSource(rawValue: model.sourceRawValue) ?? .curveMaterialised
        return DailyTargetRecord(id: model.id, date: model.date, value: model.value, source: source)
    }
}
