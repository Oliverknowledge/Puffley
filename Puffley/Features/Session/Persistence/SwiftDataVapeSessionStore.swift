import Foundation
import SwiftData

/// The SwiftData record backing a `VapeSession`. All fields are defaulted,
/// there are no relationships, and there is no `@Attribute(.unique)`
/// (CloudKit-safe, Risk 6) — same shape as `PuffEntryModel`/`CravingModel`.
/// The session is grouping metadata only; puff counts live on `PuffEntry`
/// rows stamped with this `id` (contract §1), never here.
@Model
public final class VapeSessionModel {
    public var id: UUID = UUID()
    public var startedAt: Date = Date.distantPast
    public var endedAt: Date?
    public var sourceRawValue: String = SessionSource.app.rawValue
    public var isEstimated: Bool = false

    public init(
        id: UUID = UUID(),
        startedAt: Date = .distantPast,
        endedAt: Date? = nil,
        sourceRawValue: String = SessionSource.app.rawValue,
        isEstimated: Bool = false
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.sourceRawValue = sourceRawValue
        self.isEstimated = isEstimated
    }

    public var asSession: VapeSession {
        VapeSession(id: id, startedAt: startedAt, endedAt: endedAt,
                    source: SessionSource(rawValue: sourceRawValue) ?? .app,
                    isEstimated: isEstimated)
    }

    public func apply(_ session: VapeSession) {
        startedAt = session.startedAt
        endedAt = session.endedAt
        sourceRawValue = session.source.rawValue
        isEstimated = session.isEstimated
    }
}

/// Real persistence for `VapeSessionStore`, in its own `ModelContainer`/file —
/// independent of every other feature's container (contract §3). Each call
/// opens its own `ModelContext` against the shared, `Sendable`
/// `ModelContainer` rather than holding one, matching `SwiftDataPuffStore`.
public final class SwiftDataVapeSessionStore: VapeSessionStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    /// Its own store file, separate from every other feature's, so
    /// containers never contend over the same underlying database.
    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([VapeSessionModel.self])
        let storeURL = SharedStore.url(for: "Sessions.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func activeSession() throws -> VapeSession? {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<VapeSessionModel>()
        return try context.fetch(descriptor).first(where: { $0.endedAt == nil })?.asSession
    }

    public func append(_ session: VapeSession) throws {
        let context = ModelContext(container)
        let model = VapeSessionModel(id: session.id)
        model.apply(session)
        context.insert(model)
        try context.save()
    }

    public func update(_ session: VapeSession) throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<VapeSessionModel>()
        guard let model = try context.fetch(descriptor).first(where: { $0.id == session.id }) else { return }
        model.apply(session)
        try context.save()
    }

    public func all() throws -> [VapeSession] {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<VapeSessionModel>()
        return try context.fetch(descriptor).map(\.asSession)
    }
}
