import Foundation

/// A consented "pre-arm" (contract §0, §6): the user asked Puffley to schedule a
/// local notification for the next occurrence of their risk window, which — when
/// tapped — opens the app pre-filled to start the existing delay on one tap.
/// Nothing here automates a delay; this only records the scheduled reminder and
/// its fate.
public struct Preparation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let windowStartHour: Int
    public let windowEndHour: Int
    public let targetFireDate: Date         // next occurrence of the window
    public let durationMinutes: Int
    public var state: PreparationState
    public var launchedCravingID: UUID?
    /// The support action the user committed to for this window, as an
    /// `InterventionKind.code` (personal-patterns §2). `nil` ⇒ the delay of
    /// `durationMinutes` (backward-compatible). Additive/defaulted.
    public var preparedActionCode: String?

    public init(id: UUID = UUID(), createdAt: Date,
                windowStartHour: Int, windowEndHour: Int, targetFireDate: Date,
                durationMinutes: Int, state: PreparationState = .scheduled,
                launchedCravingID: UUID? = nil, preparedActionCode: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.windowStartHour = windowStartHour
        self.windowEndHour = windowEndHour
        self.targetFireDate = targetFireDate
        self.durationMinutes = durationMinutes
        self.state = state
        self.launchedCravingID = launchedCravingID
        self.preparedActionCode = preparedActionCode
    }
}

/// `.notificationUnavailable` = the user consented but permission was denied, so
/// no timed reminder shows — the manual delay still works (contract §0 degradation).
public enum PreparationState: String, Codable, Sendable {
    case scheduled, notificationUnavailable, launched, expired, cancelled
}

/// Descriptive-only, never causal (contract §6). Two side-by-side rates the UI
/// labels as observation; the engine returns `nil` for this unless both arms
/// clear `minComparisonSamples` and logging is stable.
public struct PreparednessComparison: Equatable, Sendable {
    public let preparedResisted: Int
    public let preparedTotal: Int
    public let unpreparedResisted: Int
    public let unpreparedTotal: Int

    public init(preparedResisted: Int, preparedTotal: Int,
                unpreparedResisted: Int, unpreparedTotal: Int) {
        self.preparedResisted = preparedResisted
        self.preparedTotal = preparedTotal
        self.unpreparedResisted = unpreparedResisted
        self.unpreparedTotal = unpreparedTotal
    }
}
