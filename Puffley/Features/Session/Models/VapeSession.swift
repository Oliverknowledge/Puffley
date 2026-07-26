import Foundation

/// Optional vaping-session metadata (contract §1). A session **groups** puffs;
/// it never contributes a separate count. Puffs logged during it are ordinary
/// `PuffEntry` records stamped with this `id`. Standalone puffs (no session)
/// are unchanged and always supported.
public struct VapeSession: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let startedAt: Date
    public var endedAt: Date?
    public let source: SessionSource
    /// Provenance: true once an estimated total was confirmed on end.
    public var isEstimated: Bool

    public var isActive: Bool { endedAt == nil }

    public init(id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil,
                source: SessionSource, isEstimated: Bool = false) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.source = source
        self.isEstimated = isEstimated
    }
}

/// Where a session was started from.
public enum SessionSource: String, Codable, Sendable {
    case app, intent, control
}
