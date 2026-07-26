import Foundation

/// The Passport as plain text, for a clinician to read in about fifteen seconds.
///
/// A consultation is short and the patient is in the room. Nobody is going to scroll a
/// phone UI while someone waits, so the same facts the card shows are offered as text
/// that can be pasted straight into a consultation note.
///
/// **It contains exactly what the card contains.** Every line is a `PassportFact` the
/// engine already built and the person can already see. Nothing is added, nothing is
/// summarised into a claim, and no number appears here that is not on screen — the
/// clinician and the patient must be reading the same thing.
///
/// **It says how it was made.** The header carries the same attribution the card does:
/// these are counted from what the person logged, self-reported, not measured. A note
/// pasted into a record without that line would read as clinical measurement, which is
/// exactly the overclaim the rest of this app is built to avoid.
public enum PassportClinicianSummary {

    /// The whole Passport as text. `nil` when there is nothing counted yet — an empty
    /// summary is worse than no button, because pasting one into a record implies a
    /// finding of "nothing".
    public static func text(from snapshot: PassportSnapshot,
                            now: Date = Date(),
                            calendar: Calendar = .current) -> String? {
        guard !snapshot.isEmpty else { return nil }

        var lines: [String] = ["PUFFLEY — RECOVERY SUMMARY", snapshot.headline]
        lines.append("")

        for fact in snapshot.facts {
            // `label: value` then the qualifier underneath, mirroring the card's own
            // hierarchy so someone reading the text and someone reading the screen take
            // away the same thing in the same order.
            lines.append("\(fact.label): \(fact.value)")
            if let detail = fact.detail, !detail.isEmpty {
                lines.append("  \(detail)")
            }
        }

        // Claude's observational reading, when there is one — labelled as a reading
        // rather than a finding, because that is what it is.
        if let reading = snapshot.reading, !reading.isEmpty {
            lines.append("")
            lines.append("What Puffley noticed: \(reading)")
        }

        lines.append("")
        lines.append(snapshot.attribution)
        lines.append(Copy.notClinical)
        lines.append(Copy.generated(now, calendar: calendar))

        return lines.joined(separator: "\n")
    }

    enum Copy {
        /// The one line that stops this being mistaken for a clinical measurement. It is
        /// not a disclaimer bolted on; it is the difference between "the patient reports"
        /// and "the record shows", and a clinician needs to know which they are holding.
        static let notClinical =
            "Self-reported by the patient in the app. Not a clinical measurement."

        static func generated(_ date: Date, calendar: Calendar) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.dateFormat = "d MMM yyyy, HH:mm"
            return "Generated \(formatter.string(from: date))"
        }
    }
}
