import Foundation

/// Consent + cached-plan state for the Claude planner (claude-planner-api-contract
/// §7). Claude features are OFF until the user explicitly consents; a Settings
/// control disables them and clears any cached plan. Behind a pure protocol so
/// State/UI never touch `UserDefaults` directly.
public protocol ClaudePreferences: Sendable {
    /// `false` until the user accepts the disclosure. While false, no packet is
    /// ever sent (merely viewing the Recovery card sends nothing).
    var claudeEnabled: Bool { get set }
}

/// A locally cached, user-saved plan (contract §7, §9 "save plan"). Deletable
/// from Settings. Stored as the already-validated response DTO.
public protocol ClaudePlanCache: Sendable {
    func save(_ response: ClaudePreparationResponse)
    func load() -> ClaudePreparationResponse?
    func clear()
}

/// In-memory conformances for tests and previews.
public final class InMemoryClaudePreferences: ClaudePreferences, @unchecked Sendable {
    private let lock = NSLock()
    private var _enabled: Bool
    public init(claudeEnabled: Bool = false) { self._enabled = claudeEnabled }
    public var claudeEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _enabled }
        set { lock.lock(); defer { lock.unlock() }; _enabled = newValue }
    }
}

public final class InMemoryClaudePlanCache: ClaudePlanCache, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ClaudePreparationResponse?
    public init() {}
    public func save(_ response: ClaudePreparationResponse) { lock.lock(); defer { lock.unlock() }; stored = response }
    public func load() -> ClaudePreparationResponse? { lock.lock(); defer { lock.unlock() }; return stored }
    public func clear() { lock.lock(); defer { lock.unlock() }; stored = nil }
}
