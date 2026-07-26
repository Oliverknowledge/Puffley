import Foundation
import SwiftData

/// The SwiftData record backing a `Preparation` (recovery-engine contract §6).
/// All fields defaulted, no relationships, no `@Attribute(.unique)`
/// (CloudKit-safe) — same shape as `CravingModel`/`PuffEntryModel`.
@Model
public final class PreparationModel {
    public var id: UUID = UUID()
    public var createdAt: Date = Date.distantPast
    public var windowStartHour: Int = 0
    public var windowEndHour: Int = 0
    public var targetFireDate: Date = Date.distantPast
    public var durationMinutes: Int = DelayDuration.standard.minutes
    public var stateRawValue: String = PreparationState.scheduled.rawValue
    public var launchedCravingID: UUID?
    /// The committed support action code (personal-patterns §2). Defaulted for migration.
    public var preparedActionCode: String? = nil

    public init(id: UUID = UUID(), createdAt: Date = .distantPast,
                windowStartHour: Int = 0, windowEndHour: Int = 0,
                targetFireDate: Date = .distantPast,
                durationMinutes: Int = DelayDuration.standard.minutes,
                stateRawValue: String = PreparationState.scheduled.rawValue,
                launchedCravingID: UUID? = nil, preparedActionCode: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.windowStartHour = windowStartHour
        self.windowEndHour = windowEndHour
        self.targetFireDate = targetFireDate
        self.durationMinutes = durationMinutes
        self.stateRawValue = stateRawValue
        self.launchedCravingID = launchedCravingID
        self.preparedActionCode = preparedActionCode
    }

    public var asPreparation: Preparation {
        Preparation(id: id, createdAt: createdAt,
                    windowStartHour: windowStartHour, windowEndHour: windowEndHour,
                    targetFireDate: targetFireDate, durationMinutes: durationMinutes,
                    state: PreparationState(rawValue: stateRawValue) ?? .scheduled,
                    launchedCravingID: launchedCravingID, preparedActionCode: preparedActionCode)
    }

    public func apply(_ p: Preparation) {
        createdAt = p.createdAt
        windowStartHour = p.windowStartHour
        windowEndHour = p.windowEndHour
        targetFireDate = p.targetFireDate
        durationMinutes = p.durationMinutes
        stateRawValue = p.state.rawValue
        launchedCravingID = p.launchedCravingID
        preparedActionCode = p.preparedActionCode
    }
}

/// Real persistence for `PreparationStore`, in its own `Preparations.store`
/// file via `SharedStore` — independent of every other feature's container.
/// Each call opens its own `ModelContext` against the shared `Sendable`
/// `ModelContainer`, matching `SwiftDataCravingStore`.
public final class SwiftDataPreparationStore: PreparationStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([PreparationModel.self])
        let storeURL = SharedStore.url(for: "Preparations.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func append(_ preparation: Preparation) throws {
        let context = ModelContext(container)
        let model = PreparationModel()
        model.id = preparation.id
        model.apply(preparation)
        context.insert(model)
        try context.save()
    }

    public func update(_ preparation: Preparation) throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<PreparationModel>()
        guard let model = try context.fetch(descriptor).first(where: { $0.id == preparation.id }) else { return }
        model.apply(preparation)
        try context.save()
    }

    public func all() throws -> [Preparation] {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<PreparationModel>()
        return try context.fetch(descriptor).map(\.asPreparation)
    }

    public func activeScheduled() throws -> Preparation? {
        try all().filter { $0.state == .scheduled }.max(by: { $0.createdAt < $1.createdAt })
    }
}
