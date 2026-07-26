import Foundation

/// The four expressive states of the Puffley cloud mascot.
///
/// `rawValue` is lowercase and is used by `PuffleyMascot` to derive the
/// backing asset name (`"Mascot" + rawValue.capitalized`). Do not rename
/// cases without updating the corresponding asset catalog entries.
public enum PuffleyMascotState: String, CaseIterable, Sendable {
    /// Onboarding; ordinary static screens. Open eyes, flat mouth.
    case neutral

    /// Craving flow; delay-timer entry. Wide bright eyes, small open mouth.
    case attentive

    /// Onboarding complete; reflection complete; improving 7-day trend.
    /// Closed eyes, small smile.
    case settled

    /// Breathing timer; calm evening states. Closed eyes, lower/wider silhouette.
    case resting
}
