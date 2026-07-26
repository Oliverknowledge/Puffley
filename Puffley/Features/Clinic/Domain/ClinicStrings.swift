import Foundation

/// String helpers for the Clinic feature and the Continuity feature it feeds.
///
/// Trimming is the single most-repeated operation across both — every name, every item
/// of text, and every quote is compared or stored trimmed. It had been a `private
/// extension` copied into eleven files; this is the one definition, and
/// `ContinuityPlanDecoder` and `ContinuityPlanSummaryView` now use it instead of
/// declaring their own identical copies.
extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The trimmed value, or `nil` when there is nothing left. Distinguishes "the
    /// clinician left this blank" from "the clinician typed spaces", which matter
    /// equally and should behave identically.
    var trimmedNonEmpty: String? {
        let value = trimmed
        return value.isEmpty ? nil : value
    }

    /// Lower-cases only the first character, so an extracted item reads naturally when
    /// interpolated mid-sentence. Deliberately not `lowercased()` — that would flatten
    /// a name or an acronym further along the string.
    var lowercasedFirst: String {
        guard let first else { return self }
        return first.lowercased() + dropFirst()
    }
}
