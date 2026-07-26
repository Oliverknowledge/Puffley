import Foundation

/// What the user does with a craving (craving-recommendation contract §1).
/// Primary = creating space (a timed delay or the untimed hold); secondary = a
/// Tiny Action to fill the space. Persisted on `Craving` via the stable `code`
/// string, so the enum can gain cases without a store migration.
public enum InterventionKind: Equatable, Sendable {
    case delay(minutes: Int)     // primary — the timed pause
    case hold                    // primary — the untimed "hold, it passes"
    case tinyAction(id: String)  // secondary — a thing to do with the space

    /// Stable persistence code: `"delay:5"`, `"hold"`, `"tiny:walk"`.
    public var code: String {
        switch self {
        case .delay(let minutes): "delay:\(minutes)"
        case .hold: "hold"
        case .tinyAction(let id): "tiny:\(id)"
        }
    }

    public init?(code: String) {
        if code == "hold" { self = .hold; return }
        if code.hasPrefix("delay:"), let m = Int(code.dropFirst("delay:".count)) { self = .delay(minutes: m); return }
        if code.hasPrefix("tiny:") { self = .tinyAction(id: String(code.dropFirst("tiny:".count))); return }
        return nil
    }

    /// True for the two primary "create space" moves; false for Tiny Actions.
    public var isPrimary: Bool {
        switch self {
        case .delay, .hold: true
        case .tinyAction: false
        }
    }
}
