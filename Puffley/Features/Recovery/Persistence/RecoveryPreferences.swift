import Foundation

/// User-controlled recovery preferences (contract §4, §9): which presentation
/// mode, and whether preparation offers appear at all. Behind a pure protocol so
/// State/UI never touch `UserDefaults` directly; the concrete app-group-backed
/// implementation lives with orchestrator infrastructure.
public protocol RecoveryPreferences: Sendable {
    var mode: PresentationMode { get set }
    var offersEnabled: Bool { get set }
}

/// In-memory conformance for tests and previews.
public final class InMemoryRecoveryPreferences: RecoveryPreferences, @unchecked Sendable {
    private let lock = NSLock()
    private var _mode: PresentationMode
    private var _offersEnabled: Bool

    public init(mode: PresentationMode = .default, offersEnabled: Bool = true) {
        self._mode = mode
        self._offersEnabled = offersEnabled
    }

    public var mode: PresentationMode {
        get { lock.lock(); defer { lock.unlock() }; return _mode }
        set { lock.lock(); defer { lock.unlock() }; _mode = newValue }
    }
    public var offersEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _offersEnabled }
        set { lock.lock(); defer { lock.unlock() }; _offersEnabled = newValue }
    }
}
