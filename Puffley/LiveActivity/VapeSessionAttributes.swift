import Foundation
import ActivityKit

/// Shared attributes for the vaping-session Live Activity. Compiled into both
/// the app (which starts, updates and ends it) and the widget extension (which
/// renders it). Unlike the craving delay, the session's puff count changes as
/// the session runs, so it lives in the dynamic `ContentState`; the elapsed
/// time derives from `startedAt` via `Text(_:style:)`.
struct VapeSessionAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var puffCount: Int
    }

    let sessionID: String
    let startedAt: Date
}
