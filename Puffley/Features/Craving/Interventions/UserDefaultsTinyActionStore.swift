import Foundation

/// `UserDefaults`-backed `TinyActionStore` (craving-recommendation contract §1).
/// Persists ONLY the user-created actions; `all()` always returns the built-in
/// `TinyActionCatalog.defaults` first, then the custom ones — so the defaults can
/// never be lost or removed, and existing installs need no migration (an absent
/// key reads back as no custom actions).
///
/// Uses the app-group suite when available (graceful fallback to `.standard`),
/// mirroring `SharedStore` / `UserDefaultsClaudePreferences`.
public final class UserDefaultsTinyActionStore: TinyActionStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "craving.tinyActions.custom"
    private let enabledKey = "craving.tinyActions.enabled"
    private let lock = NSLock()

    /// Fewer options offered by default (the person can turn the rest on in
    /// Settings). Waiting and holding are always available separately, so a
    /// craving still has plenty to reach for.
    static let defaultEnabledIDs: Set<String> = ["water", "walk", "gum"]

    public init() { self.defaults = UserDefaults(suiteName: SharedStore.appGroupID) ?? .standard }
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func all() -> [TinyAction] {
        TinyActionCatalog.defaults + loadCustom()
    }

    public func add(_ action: TinyAction) {
        lock.lock(); defer { lock.unlock() }
        var custom = loadCustomUnlocked()
        // Never shadow a built-in id, and never duplicate a custom one.
        guard !TinyActionCatalog.defaults.contains(where: { $0.id == action.id }),
              !custom.contains(where: { $0.id == action.id }) else { return }
        // A user-created action is always `isCustom`, whatever the caller passed.
        custom.append(TinyAction(id: action.id, label: action.label,
                                 systemImage: action.systemImage, isCustom: true))
        save(custom)
    }

    public func remove(id: String) {
        lock.lock(); defer { lock.unlock() }
        var custom = loadCustomUnlocked()
        custom.removeAll { $0.id == id }   // built-in defaults are never removable
        save(custom)
    }

    // MARK: - Enabled ("Other options" the person chose to see)

    public func isEnabled(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        // Absent key ⇒ first run ⇒ the reduced default set; custom actions default on.
        guard let stored = loadEnabledUnlocked() else {
            return Self.defaultEnabledIDs.contains(id)
                || loadCustomUnlocked().contains { $0.id == id }
        }
        return stored.contains(id)
    }

    public func setEnabled(_ id: String, _ enabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        // Materialise the current effective set, then flip this one.
        var set = loadEnabledUnlocked() ?? Self.defaultEnabledIDs.union(loadCustomUnlocked().map(\.id))
        if enabled { set.insert(id) } else { set.remove(id) }
        defaults.set(Array(set), forKey: enabledKey)
    }

    private func loadEnabledUnlocked() -> Set<String>? {
        guard let arr = defaults.stringArray(forKey: enabledKey) else { return nil }
        return Set(arr)
    }

    // MARK: - Backing store

    private func loadCustom() -> [TinyAction] {
        lock.lock(); defer { lock.unlock() }
        return loadCustomUnlocked()
    }

    private func loadCustomUnlocked() -> [TinyAction] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([TinyAction].self, from: data) else { return [] }
        return decoded
    }

    private func save(_ custom: [TinyAction]) {
        guard let data = try? JSONEncoder().encode(custom) else { return }
        defaults.set(data, forKey: key)
    }
}
