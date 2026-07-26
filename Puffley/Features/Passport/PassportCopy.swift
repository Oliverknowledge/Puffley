import Foundation

/// The ONLY source of user-facing strings on the Recovery Passport, mirroring
/// `PersonalPatternsCopy`'s ownership rule: the view lays out, the copy layer words,
/// and the engine owns every number.
///
/// **Non-causal, non-comparative.** Nothing here says improved, reduced, decreased,
/// went down, trend, thanks to, or because of (`NoImprovementClaimTests`' denylist).
/// Where two numbers matter — today's level and the starting level — both are simply
/// *stated*, and the reader draws their own conclusion. There is no percentage, no
/// confidence score, and no streak anywhere in this file.
///
/// **Units.** The daily number is puffs. The unit is written into the fact's *label*
/// ("Puffs a day") so the value stays a scannable numeral, and "puffs" is the same
/// word the rest of the app uses (`ProjectionNumber` "puffs a year", Progress' "No
/// puffs logged last week", Settings' export copy).
public enum PassportCopy {

    // MARK: Headline — position, not performance

    /// One plain sentence naming where the person is heading and, when there is
    /// logged history to count, how long they have been going.
    ///
    /// - Parameter daysIn: calendar days since the first logged day, inclusive.
    ///   `nil` when nothing has been logged — the day clause is then omitted rather
    ///   than rendered as "0 days".
    public static func headline(mode: RecoveryGoalMode, targetDate: Date?, daysIn: Int?,
                                now: Date, calendar: Calendar) -> String {
        switch mode {
        case .gradualReduction:
            guard let daysIn, daysIn > 0 else { return "You're cutting down gradually." }
            return "You're cutting down gradually — \(daysIn) \(pluralized(daysIn, "day")) in."

        case .zeroByDate:
            guard let targetDate else {
                return "You're heading to zero — pick your quit day when you're ready."
            }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                               to: calendar.startOfDay(for: targetDate)).day ?? 0
            if days > 0 {
                return "You're heading to zero by \(dayMonth(targetDate, calendar: calendar)) "
                    + "— \(days) \(pluralized(days, "day")) to go."
            } else if days == 0 {
                return "You're heading to zero — today is your quit day."
            }
            return "Your quit day was \(dayMonth(targetDate, calendar: calendar))."

        case .relapsePrevention:
            guard let targetDate else { return "You're staying off, one day at a time." }
            let days = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: targetDate),
                                                      to: calendar.startOfDay(for: now)).day ?? 0)
            guard days > 0 else { return "You stopped today." }
            return "You've been staying off for \(days) \(pluralized(days, "day"))."
        }
    }

    // MARK: Facts

    /// "Puffs a day" / "About 12". A mean over logged days is always approximate, so
    /// the value always carries "About" — never a bare figure implying a measurement.
    public static let dailyLevelLabel = "Puffs a day"

    public static func dailyLevelValue(recentAverage: Int) -> String {
        "About \(recentAverage)"
    }

    /// The one short line under the value. Names the **starting number** — the locked
    /// term for the taper origin — and states its unit, so neither figure on this fact
    /// is an unlabelled count. Both are the person's own, and neither is framed as a
    /// change: the pass states two numbers and lets the reader draw the conclusion.
    public static func dailyLevelDetail(startingNumber: Int) -> String? {
        guard startingNumber > 0 else { return nil }
        return "Your starting number was \(startingNumber) \(pluralized(startingNumber, "puff")) a day."
    }

    public static func dailyLevelExpanded(recentAverage: Int, startingNumber: Int, isEstimate: Bool) -> String {
        var line = "Across the days you logged this week, that averages about "
            + "\(recentAverage) \(pluralized(recentAverage, "puff")) a day."
        if startingNumber > 0 {
            line += " Your starting number — your own estimate when you set up Puffley — was "
                + "\(startingNumber) \(pluralized(startingNumber, "puff")) a day."
        }
        line += isEstimate
            ? " Some of those days include entries you logged as estimates — self-reported, not measured."
            : " Self-reported, not measured."
        return line
    }

    public static let whatYouLeanOnLabel = "What you lean on"
    public static let hardestMomentLabel = "Hardest moments"
    public static let cravingsRecordedLabel = "Cravings recorded"

    /// The short face line for a pattern fact: the same counts the finding carries,
    /// phrased as what *followed*, never as what worked.
    public static func passedLine(passed: Int, total: Int, contextLabel: String) -> String {
        "The craving passed in \(passed) of \(total) recorded "
            + "\(contextLabel) \(pluralized(total, "moment"))."
    }

    public static func cravingsRecordedValue(passed: Int, total: Int) -> String {
        "\(passed) of \(total) passed"
    }

    public static func cravingsRecordedExpanded(passed: Int, total: Int) -> String {
        "You've recorded \(total) \(pluralized(total, "craving")) with an outcome so far. "
            + "In \(passed) of them the craving passed. "
            + "The rest are recorded exactly the same way — they are data, not failures."
    }

    // MARK: The clinician's fact

    /// Names the clinician in the label, so the value underneath is unambiguously
    /// *theirs* rather than another number Puffley worked out.
    public static func clinicianPlanLabel(clinician: String) -> String {
        "\(clinician) agreed"
    }

    /// The target, or the review alone when no number was named. Never invents one.
    public static func clinicianPlanValue(target: Int?) -> String {
        guard let target else { return "A plan with you" }
        return target == 0 ? "None a day" : "\(target) a day"
    }

    public static func clinicianPlanReview(date: Date, calendar: Calendar) -> String {
        "You see them again on \(dayMonth(date, calendar: calendar))."
    }

    public static func clinicianPlanExpanded(clinician: String, target: Int?,
                                             reviewDate: Date?, calendar: Calendar) -> String {
        var line = "This is the one number here Puffley did not count. "
        if let target {
            let amount = target == 0 ? "none a day" : "\(target) \(pluralized(target, "puff")) a day"
            line += "\(clinician) recorded \(amount) as what you were aiming for"
        } else {
            line += "\(clinician) set up a plan with you"
        }
        if let reviewDate {
            line += ", and you see them again on \(dayMonth(reviewDate, calendar: calendar))"
        }
        return line + ". Puffley shows it as they set it, and never changes it on its own."
    }

    // MARK: The pass's own voice

    /// The authority line. This — not a clinician, a clinic, or a signature — is
    /// what makes the pass complete on its own.
    public static let attribution = "Every number here was counted from what you logged."

    /// The single dignified empty state. It promises no data it does not have, and
    /// it still says something true and useful: what the pass is, and its one rule.
    public static let emptyBody =
        "Your passport fills in as you log. Puffley will only ever put a number here "
        + "that it counted from your own records — nothing guessed, nothing averaged in "
        + "from anyone else."

    /// The disclosure sheet's method paragraph.
    public static let method =
        "Puffley counts your own logged entries and the cravings you recorded, then shows "
        + "the few things it can state plainly. Averages are taken across the days you "
        + "actually logged. A pattern only appears once there are enough recorded moments "
        + "spread over several days — small samples stay quiet. Everything here is "
        + "self-reported, not measured, and describes what tended to follow rather than "
        + "what made the difference."

    public static let readingTitle = "Puffley's read"
    public static let disclosureTitle = "What's behind this"

    // MARK: Accessibility

    /// One spoken string per fact — label, value, then the short line — so VoiceOver
    /// reads a fact as a single coherent sentence rather than three fragments.
    public static func factAccessibilityLabel(_ fact: PassportFact) -> String {
        var parts = ["\(fact.label): \(fact.value)"]
        if let detail = fact.detail { parts.append(detail) }
        return parts.joined(separator: ". ")
    }

    // MARK: Helpers

    static func pluralized(_ count: Int, _ singular: String) -> String {
        count == 1 ? singular : singular + "s"
    }

    static func capitalizedFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }

    /// "12 August" — day and month only. A passport shows a date, not a timestamp.
    static func dayMonth(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .autoupdatingCurrent
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return formatter.string(from: date)
    }
}
