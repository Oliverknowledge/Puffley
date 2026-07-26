import Foundation

/// Storage abstraction for `Preparation` records (contract §6, §9). DTOs only
/// in/out — no SwiftData type leaks past `Persistence/`. A concrete
/// `SwiftDataPreparationStore` (its own `Preparations.store`) and this in-memory
/// conformance are the only implementations.
public protocol PreparationStore: Sendable {
    func append(_ preparation: Preparation) throws
    func update(_ preparation: Preparation) throws     // by id
    func all() throws -> [Preparation]
    /// The most recent preparation still `.scheduled` (a pending pre-arm), if any.
    func activeScheduled() throws -> Preparation?
}

/// In-memory conformance for tests and previews.
public final class InMemoryPreparationStore: PreparationStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Preparation] = []

    public init() {}

    public func append(_ preparation: Preparation) throws {
        lock.lock(); defer { lock.unlock() }
        items.append(preparation)
    }
    public func update(_ preparation: Preparation) throws {
        lock.lock(); defer { lock.unlock() }
        if let i = items.firstIndex(where: { $0.id == preparation.id }) { items[i] = preparation }
    }
    public func all() throws -> [Preparation] {
        lock.lock(); defer { lock.unlock() }
        return items
    }
    public func activeScheduled() throws -> Preparation? {
        lock.lock(); defer { lock.unlock() }
        return items.filter { $0.state == .scheduled }.max(by: { $0.createdAt < $1.createdAt })
    }
}
