import Foundation

/// Storage abstraction for `VapeSession` (contract §1, §3). DTO in/out — no
/// SwiftData type leaks past `Persistence/`. Agent B owns the SwiftData
/// conformance; this protocol + the in-memory conformance are the frozen shape.
public protocol VapeSessionStore: Sendable {
    /// The single open session (`endedAt == nil`), if any. At most one exists.
    func activeSession() throws -> VapeSession?
    func append(_ session: VapeSession) throws
    func update(_ session: VapeSession) throws   // by id; ending an ended one is a no-op
    func all() throws -> [VapeSession]
}

/// In-memory conformance for tests and previews.
public final class InMemoryVapeSessionStore: VapeSessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [VapeSession] = []

    public init() {}

    public func activeSession() throws -> VapeSession? {
        lock.lock(); defer { lock.unlock() }
        return sessions.first { $0.endedAt == nil }
    }
    public func append(_ session: VapeSession) throws {
        lock.lock(); defer { lock.unlock() }
        sessions.append(session)
    }
    public func update(_ session: VapeSession) throws {
        lock.lock(); defer { lock.unlock() }
        if let i = sessions.firstIndex(where: { $0.id == session.id }) { sessions[i] = session }
    }
    public func all() throws -> [VapeSession] {
        lock.lock(); defer { lock.unlock() }
        return sessions
    }
}
