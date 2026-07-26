import Foundation

/// Abstracts the completion notification so the flow is testable and works
/// fully when permission is denied (rule 5). `import UserNotifications` is
/// confined to `Services/` — this protocol and `NoopNotificationScheduler`
/// stay Foundation-only so `State/` and `Models/` never need it.
public protocol DelayNotificationScheduling: Sendable {
    func requestAuthorizationIfNeeded() async
    func scheduleCompletion(cravingID: UUID, at fireDate: Date) async
    func cancel(cravingID: UUID) async
}

/// No-op conformance for previews and tests — never touches the system.
public final class NoopNotificationScheduler: DelayNotificationScheduling {
    public init() {}
    public func requestAuthorizationIfNeeded() async {}
    public func scheduleCompletion(cravingID: UUID, at fireDate: Date) async {}
    public func cancel(cravingID: UUID) async {}
}
