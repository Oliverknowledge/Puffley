import Foundation

/// Storage abstraction for `PuffEntry`. `import SwiftData` is confined to
/// this directory (contract, integration gate #3) — `SwiftDataPuffStore`
/// is the only conforming type that touches it.
///
/// Absence of entries for a day is never a stored zero row: `entries` for
/// an unlogged day returns an empty array, not a placeholder. Grouping is
/// by `calendar.startOfDay(timestamp) == calendar.startOfDay(date)`.
public protocol PuffStore: Sendable {
    func entries(onDayOf date: Date, calendar: Calendar) throws -> [PuffEntry]
    /// All puffs stamped with `id` (a vaping session). Standalone puffs
    /// (`sessionId == nil`) are never returned. A session's displayed count is
    /// the sum of `count` over these (contract §1) — the session never stores a
    /// separate aggregate.
    func entries(inSession id: UUID) throws -> [PuffEntry]
    func append(_ entry: PuffEntry) throws
    func remove(id: UUID) throws
    func allEntries() throws -> [PuffEntry]   // for tests/relaunch verification
}

/// In-memory conformance for tests and SwiftUI previews. No persistence
/// across process launches by design.
public final class InMemoryPuffStore: PuffStore, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [PuffEntry] = []

    public init() {}

    public func entries(onDayOf date: Date, calendar: Calendar) throws -> [PuffEntry] {
        lock.lock(); defer { lock.unlock() }
        let day = calendar.startOfDay(for: date)
        return entries.filter { calendar.startOfDay(for: $0.timestamp) == day }
    }

    public func entries(inSession id: UUID) throws -> [PuffEntry] {
        lock.lock(); defer { lock.unlock() }
        return entries.filter { $0.sessionId == id }
    }

    public func append(_ entry: PuffEntry) throws {
        lock.lock(); defer { lock.unlock() }
        entries.append(entry)
    }

    public func remove(id: UUID) throws {
        lock.lock(); defer { lock.unlock() }
        entries.removeAll { $0.id == id }
    }

    public func allEntries() throws -> [PuffEntry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }
}
