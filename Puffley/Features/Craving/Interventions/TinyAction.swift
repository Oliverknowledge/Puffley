import Foundation

/// A small "thing to do with the space" (craving-recommendation contract §1).
/// Secondary to the pause — surfaced as the alternate on escalation, or as a
/// quiet suggestion. A fixed default set ships; users can add their own later
/// (`isCustom`).
public struct TinyAction: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let label: String
    public let systemImage: String
    public let isCustom: Bool

    public init(id: String, label: String, systemImage: String, isCustom: Bool = false) {
        self.id = id
        self.label = label
        self.systemImage = systemImage
        self.isCustom = isCustom
    }
}

public enum TinyActionCatalog {
    /// The built-in Tiny Actions. Generic, non-clinical, calm.
    public static let defaults: [TinyAction] = [
        TinyAction(id: "water", label: "Drink some water", systemImage: "drop"),
        TinyAction(id: "walk", label: "Take a short walk", systemImage: "figure.walk"),
        TinyAction(id: "stretch", label: "Stretch for a moment", systemImage: "figure.flexibility"),
        TinyAction(id: "gum", label: "Chew some gum", systemImage: "mouth"),
        TinyAction(id: "teeth", label: "Brush your teeth", systemImage: "sparkles"),
    ]

    public static func label(_ id: String, custom: [TinyAction] = []) -> String? {
        (defaults + custom).first { $0.id == id }?.label
    }
}

/// Storage for Tiny Actions (defaults + user-created). Protocol so State/UI never
/// touch persistence; the orchestrator provides an app-group `UserDefaults` impl.
public protocol TinyActionStore: Sendable {
    /// Defaults followed by any user-created actions.
    func all() -> [TinyAction]
    func add(_ action: TinyAction)
    func remove(id: String)
    /// Whether this action is offered as an "Other option" during a craving. The
    /// person chooses this in Settings; a store may ship fewer enabled by default.
    func isEnabled(_ id: String) -> Bool
    func setEnabled(_ id: String, _ enabled: Bool)
}

public extension TinyActionStore {
    // Default: everything enabled. Real persistence overrides these; in-memory /
    // test doubles keep the previous "all actions offered" behaviour untouched.
    func isEnabled(_ id: String) -> Bool { true }
    func setEnabled(_ id: String, _ enabled: Bool) {}
    /// The enabled subset, in `all()` order — exactly what the craving flow offers.
    func enabledActions() -> [TinyAction] { all().filter { isEnabled($0.id) } }
}

public final class InMemoryTinyActionStore: TinyActionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var custom: [TinyAction] = []
    /// Tracks only what has been turned OFF, so the default is "all enabled" —
    /// existing tests and previews see every action, exactly as before.
    private var disabled: Set<String> = []
    public init() {}
    public func all() -> [TinyAction] {
        lock.lock(); defer { lock.unlock() }
        return TinyActionCatalog.defaults + custom
    }
    public func add(_ action: TinyAction) {
        lock.lock(); defer { lock.unlock() }
        guard !custom.contains(where: { $0.id == action.id }) else { return }
        custom.append(action)
    }
    public func remove(id: String) {
        lock.lock(); defer { lock.unlock() }
        custom.removeAll { $0.id == id }   // built-in defaults are never removable
    }
    public func isEnabled(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !disabled.contains(id)
    }
    public func setEnabled(_ id: String, _ enabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        if enabled { disabled.remove(id) } else { disabled.insert(id) }
    }
}
