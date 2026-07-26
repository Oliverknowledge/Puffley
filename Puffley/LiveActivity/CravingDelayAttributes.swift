import Foundation
import ActivityKit

/// Shared attributes for the craving-delay Live Activity (the Lock Screen
/// craving-delay demo). Compiled into **both** the app — which starts and ends
/// the activity — and the widget extension, which renders it.
///
/// The countdown end is fixed the moment the delay starts, so it lives in the
/// static attributes and the UI drives itself with `Text(timerInterval:)` — no
/// per-second content updates are needed, which keeps the activity cheap.
struct CravingDelayAttributes: ActivityAttributes {
    /// Nothing on the delay changes second-to-second, so the dynamic state is
    /// empty — the countdown is derived from `endsAt` below.
    public struct ContentState: Codable, Hashable {}

    /// The craving this delay belongs to, so the "It passed" / "I vaped"
    /// buttons resolve exactly this one (never a stale or newer craving).
    let cravingID: String
    let startedAt: Date
    let delayMinutes: Int

    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(delayMinutes * 60)) }
}
