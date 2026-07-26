import Foundation
import SwiftData

/// The SwiftData record backing puff tracking. All fields are defaulted,
/// there are no relationships, and there is no `@Attribute(.unique)`
/// (CloudKit-safe, Risk 6) — same shape as `OnboardingRecord`.
@Model
public final class PuffEntryModel {
    public var id: UUID = UUID()
    public var timestamp: Date = Date.distantPast
    public var count: Int = 1
    public var isEstimate: Bool = false
    /// The vaping session this puff belongs to, or `nil` for standalone puffs.
    /// Optional + defaulted (no `@Attribute(.unique)`) so it is CloudKit-safe
    /// and lightweight-migrates over existing rows as `nil` (contract §1).
    public var sessionId: UUID?

    public init(id: UUID = UUID(), timestamp: Date = .distantPast, count: Int = 1,
                isEstimate: Bool = false, sessionId: UUID? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.count = count
        self.isEstimate = isEstimate
        self.sessionId = sessionId
    }
}

/// Real persistence for `PuffStore`, in its own `ModelContainer`/file —
/// independent of the onboarding container (contract). Each call opens its
/// own `ModelContext` against the shared, `Sendable` `ModelContainer`
/// rather than holding one, matching `SwiftDataOnboardingStore`.
public final class SwiftDataPuffStore: PuffStore, Sendable {
    private let container: ModelContainer

    public init(container: ModelContainer) {
        self.container = container
    }

    /// Its own store file, separate from onboarding's, so the two
    /// containers can never contend over the same underlying database.
    public static func makeDefaultContainer() throws -> ModelContainer {
        let schema = Schema([PuffEntryModel.self])
        let storeURL = SharedStore.url(for: "PuffEntries.store")
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public func entries(onDayOf date: Date, calendar: Calendar) throws -> [PuffEntry] {
        let day = calendar.startOfDay(for: date)
        return try allEntries().filter { calendar.startOfDay(for: $0.timestamp) == day }
    }

    public func entries(inSession id: UUID) throws -> [PuffEntry] {
        try allEntries().filter { $0.sessionId == id }
    }

    public func append(_ entry: PuffEntry) throws {
        let context = ModelContext(container)
        context.insert(PuffEntryModel(id: entry.id, timestamp: entry.timestamp,
                                       count: entry.count, isEstimate: entry.isEstimate,
                                       sessionId: entry.sessionId))
        try context.save()
    }

    public func remove(id: UUID) throws {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<PuffEntryModel>()
        for model in try context.fetch(descriptor) where model.id == id {
            context.delete(model)
        }
        try context.save()
    }

    public func allEntries() throws -> [PuffEntry] {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<PuffEntryModel>()
        return try context.fetch(descriptor).map {
            PuffEntry(id: $0.id, timestamp: $0.timestamp, count: $0.count,
                      isEstimate: $0.isEstimate, sessionId: $0.sessionId)
        }
    }
}
