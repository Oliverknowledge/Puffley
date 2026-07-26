import Foundation

/// One-shot hand-off from the "I'm having a craving" App Shortcut (the intent the
/// Action Button runs) to the app UI. The intent opens the app and sets the flag;
/// the app consumes it once on becoming active and presents the craving flow — so
/// pressing the Action Button drops the person straight into the supportive delay,
/// exactly like tapping "I'm having a craving" in the app.
///
/// Uses standard `UserDefaults` (shared across the app's OWN processes — the intent
/// runs in-app when it opens the app), so it needs no App Group and works on
/// free-team builds where the group entitlement is stripped.
public enum ActionButtonHandoff {
    private static let key = "pendingActionButtonCraving"

    /// Mark that the app should open into the craving flow.
    public static func request() {
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Returns `true` exactly once per request, clearing it.
    public static func consume() -> Bool {
        guard UserDefaults.standard.bool(forKey: key) else { return false }
        UserDefaults.standard.removeObject(forKey: key)
        return true
    }
}
