import Foundation

/// `UserDefaults`-backed `RecoveryPreferences` (contract §4, §9). Uses the
/// app-group suite when available — so the mode chosen in the app is the same
/// mode any extension surface would read — falling back to `.standard` when the
/// group suite can't be opened (tests, hosts lacking the capability), mirroring
/// `SharedStore`'s graceful degradation.
public final class UserDefaultsRecoveryPreferences: RecoveryPreferences, @unchecked Sendable {
    private let defaults: UserDefaults
    private let modeKey = "recovery.presentationMode"
    private let offersKey = "recovery.offersEnabled"

    public init() {
        self.defaults = UserDefaults(suiteName: SharedStore.appGroupID) ?? .standard
    }

    /// Test seam.
    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var mode: PresentationMode {
        get {
            guard let raw = defaults.string(forKey: modeKey),
                  let mode = PresentationMode(rawValue: raw) else { return .default }
            return mode
        }
        set { defaults.set(newValue.rawValue, forKey: modeKey) }
    }

    public var offersEnabled: Bool {
        get {
            // Default ON, but only when nothing is stored — an explicit `false`
            // must survive (object(forKey:) distinguishes unset from false).
            guard defaults.object(forKey: offersKey) != nil else { return true }
            return defaults.bool(forKey: offersKey)
        }
        set { defaults.set(newValue, forKey: offersKey) }
    }
}
