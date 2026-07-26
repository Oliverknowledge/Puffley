import Foundation

/// One logged puff-count event. `+1` produces one of these with `count == 1,
/// isEstimate == false`; `+5` and retroactive entry always set
/// `isEstimate == true` — an estimate is never presented as an exact count
/// (Principle 2, data honesty).
///
/// `PuffEntry` is a plain value type — no SwiftData import here or anywhere
/// under `Models/` (contract, integration gate #3). `Persistence/` maps
/// this to and from its own `@Model` storage type.
public struct PuffEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let count: Int          // +1 -> 1, +5 -> 5, retroactive -> user value
    public let isEstimate: Bool    // +1 -> false, +5 -> true, retroactive -> true
    /// The vaping session this puff belongs to, if it was logged during one.
    /// `nil` = standalone (the default; standalone logging is unchanged). See
    /// `docs/phase-intents-api-contract.md` §1 — sessions group puffs, they
    /// never add a separate count.
    public let sessionId: UUID?

    public init(id: UUID = UUID(), timestamp: Date, count: Int, isEstimate: Bool, sessionId: UUID? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.count = count
        self.isEstimate = isEstimate
        self.sessionId = sessionId
    }
}
