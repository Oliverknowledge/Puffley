import Foundation

/// Abstracts the "pre-arm" notification so the flow is testable and works fully
/// when permission is denied (contract §0). `import UserNotifications` is
/// confined to the concrete `UserNotificationPreparationScheduler` in
/// `Services/` — this protocol and the no-op stay Foundation-only.
///
/// `schedule` returns whether a timed reminder was actually placed: `false`
/// means permission was denied/undetermined, and the caller records the
/// preparation as `.notificationUnavailable` while keeping the manual delay
/// available. No method ever starts a delay or a Live Activity (contract §0).
public protocol PreparationScheduling: Sendable {
    /// Requests notification authorization lazily; never blocks on the result.
    func requestAuthorizationIfNeeded() async
    /// Schedules a local notification for `fireDate`, carrying `preparationID`
    /// and `durationMinutes` so the tap can open a pre-filled delay. Returns
    /// `true` iff a reminder was placed.
    func schedule(preparationID: UUID, fireDate: Date, durationMinutes: Int) async -> Bool
    /// Cancels the pending pre-arm notification for a preparation.
    func cancel(preparationID: UUID) async
}

/// No-op conformance for previews and tests — never touches the system, always
/// reports "no reminder placed" so the degraded path is exercised by default.
public final class NoopPreparationScheduler: PreparationScheduling {
    public init() {}
    public func requestAuthorizationIfNeeded() async {}
    public func schedule(preparationID: UUID, fireDate: Date, durationMinutes: Int) async -> Bool { false }
    public func cancel(preparationID: UUID) async {}
}
