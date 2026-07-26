import Foundation

/// Shared base directory for every SwiftData store file.
///
/// When the app-group entitlement is present — the app process **and** the
/// widget-extension process (Live Activities, Control Center / Lock Screen
/// Controls) — the stores live in the group container, so a Control that
/// logs a puff writes the *same* database the app reads on next launch, and
/// vice-versa. Without the entitlement (unit tests, or any host lacking the
/// capability) it falls back to `Application Support`, so existing behaviour
/// and the whole test suite are unchanged.
///
/// This is a location-only change: filenames are unchanged, so a store's
/// records are unaffected wherever it resolves.
public enum SharedStore {
    /// Keep in sync with the `com.apple.security.application-groups`
    /// entitlement on **both** the app and the widget-extension target.
    public static let appGroupID = "group.com.puffley.Puffley"

    /// Directory that store files are created in: the app-group container when
    /// available, else Application Support.
    public static var containerURL: URL {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? URL.applicationSupportDirectory
    }

    /// Full URL for a named store file, e.g. `url(for: "PuffEntries.store")`.
    public static func url(for storeName: String) -> URL {
        containerURL.appending(path: storeName)
    }
}
