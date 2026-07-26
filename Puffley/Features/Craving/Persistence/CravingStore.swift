import Foundation

/// Storage abstraction for the Craving domain (contract B2). DTOs only in
/// and out — no SwiftData type leaks past `Persistence/`.
public protocol CravingStore: Sendable {
    func append(_ craving: Craving) throws
    func update(_ craving: Craving) throws       // by id
    func all() throws -> [Craving]
    func lastUsedDuration() throws -> DelayDuration?
    func setLastUsedDuration(_ duration: DelayDuration) throws
}

/// In-memory conformance for tests and previews.
public final class InMemoryCravingStore: CravingStore, @unchecked Sendable {
    private let lock = NSLock()
    private var cravings: [Craving] = []
    private var lastUsed: DelayDuration?

    public init() {}

    public func append(_ craving: Craving) throws {
        lock.lock(); defer { lock.unlock() }
        cravings.append(craving)
    }
    public func update(_ craving: Craving) throws {
        lock.lock(); defer { lock.unlock() }
        if let i = cravings.firstIndex(where: { $0.id == craving.id }) { cravings[i] = craving }
    }
    public func all() throws -> [Craving] {
        lock.lock(); defer { lock.unlock() }
        return cravings
    }
    public func lastUsedDuration() throws -> DelayDuration? {
        lock.lock(); defer { lock.unlock() }
        return lastUsed
    }
    public func setLastUsedDuration(_ duration: DelayDuration) throws {
        lock.lock(); defer { lock.unlock() }
        lastUsed = duration
    }
}
