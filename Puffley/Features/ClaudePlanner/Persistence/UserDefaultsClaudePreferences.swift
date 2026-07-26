import Foundation

/// Claude is a **built-in** capability, not a feature to switch on: the intelligence
/// is core to how Puffley works, so `claudeEnabled` is always true in production.
/// Reliability (not consent) is handled elsewhere — every Claude call fails closed
/// to the deterministic engine, so the app is fully functional offline. The setter
/// is retained for API compatibility and test doubles but does not turn the app's
/// intelligence off. (Coarse, on-device-derived context only ever leaves the device;
/// the app holds no API key.)
public final class UserDefaultsClaudePreferences: ClaudePreferences, @unchecked Sendable {
    public init() {}
    public init(defaults: UserDefaults) {}

    public var claudeEnabled: Bool {
        get { true }
        set { /* built-in: intelligence is not user-toggleable */ }
    }
}

/// `UserDefaults`-backed cache for a single user-saved plan (contract §7, §9).
/// Stored as the already-validated response JSON; cleared from Settings.
public final class UserDefaultsClaudePlanCache: ClaudePlanCache, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "claude.savedPlan"

    public init() { self.defaults = UserDefaults(suiteName: SharedStore.appGroupID) ?? .standard }
    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func save(_ response: ClaudePreparationResponse) {
        guard let data = try? JSONEncoder().encode(response) else { return }
        defaults.set(data, forKey: key)
    }
    public func load() -> ClaudePreparationResponse? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ClaudePreparationResponse.self, from: data)
    }
    public func clear() { defaults.removeObject(forKey: key) }
}
