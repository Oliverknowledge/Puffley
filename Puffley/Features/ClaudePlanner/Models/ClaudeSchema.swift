import Foundation

/// Versioned schema numbers for the Claude preparation-planner contract
/// (claude-planner-api-contract §1, §2). Both the request packet and the
/// response carry a `schemaVersion`; a mismatch fails validation closed (§3.1),
/// so the app and proxy can evolve the shape without silently misreading each
/// other.
public enum ClaudeSchema {
    public static let request = 1
    public static let response = 1
}
