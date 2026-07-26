import Foundation

/// Persistence for the one shared `PersonalRecoveryState` document. The whole loop
/// reads and writes through this — there is a single stored copy, not one per
/// feature. Codable JSON keeps it simple and inspectable; the `version` field
/// gates migration (an incompatible or corrupt document fails safe to `.empty`,
/// never a crash and never stale garbage).
public protocol RecoveryStateStore: AnyObject {
    func load() -> PersonalRecoveryState
    func save(_ state: PersonalRecoveryState)
    /// Wipe the shared model (used by "delete my data").
    func clear()
}

public final class UserDefaultsRecoveryStateStore: RecoveryStateStore {
    private let defaults: UserDefaults
    private let key = "recovery.personalState"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> PersonalRecoveryState {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(PersonalRecoveryState.self, from: data)
        else { return .empty }
        // Fail-safe migration: an older/newer schema resets rather than mis-reads.
        guard decoded.version == PersonalRecoveryState.currentVersion else { return .empty }
        return decoded
    }

    public func save(_ state: PersonalRecoveryState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: key)
    }

    public func clear() { defaults.removeObject(forKey: key) }
}

/// In-memory store for tests, previews, and the debug demo.
public final class InMemoryRecoveryStateStore: RecoveryStateStore {
    private var state: PersonalRecoveryState
    public init(seed: PersonalRecoveryState = .empty) { self.state = seed }
    public func load() -> PersonalRecoveryState { state }
    public func save(_ state: PersonalRecoveryState) { self.state = state }
    public func clear() { state = .empty }
}
