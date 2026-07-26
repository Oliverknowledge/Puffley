import Foundation

/// Maps existing domain data into a `PassportSnapshot`. Pure, synchronous, and
/// side-effect free — it reads no store, holds no state, and is entirely testable.
///
/// **The one hard rule.** A fact is emitted *only* when the data behind it exists.
/// Nothing here fabricates, rounds up from nothing, or fills a slot to reach three.
/// Two facts is a correct pass; zero facts is a correct pass (the empty state).
///
/// **Why a priority list rather than three fixed slots.** Fixed slots break the
/// moment one source is empty — you get a row reading "0", which is the dishonest
/// skeleton this feature exists to avoid. Instead the candidates below are generated
/// in priority order and the first `maxFacts` survive, so the pass degrades by
/// getting *shorter*, never emptier-looking.
///
/// **Priority order and why.** The three primary facts answer three different
/// questions, so the pass never repeats itself:
/// 1. `dailyLevel` — *what is my number?* The one fact almost every user has, and
///    the only one on the pass that speaks to consumption.
/// 2. `whatYouLeanOn` — *what am I doing about it?* The person's own agency.
/// 3. `hardestMoment` — *when is it hardest?* Self-knowledge they can act on.
/// 4. `cravingsRecorded` — the early-days stand-in. It only ever appears when the
///    patterns engine has not yet earned a finding, so the pass says something true
///    about cravings from the very first logged one instead of waiting weeks.
///
/// **No Claude on the face.** `reading` is carried through to the disclosure sheet
/// only. With three slots, mixing one Claude reading in among recorded facts would
/// put a reading at a fact's visual weight — exactly what `ProvenanceLevel`'s safety
/// invariant forbids. So every fact on the face is `.appRecorded` by construction.
public enum PassportBuilder {

    /// The Wallet discipline: three facts on the primary face, never four.
    public static let maxFacts = 3

    /// - Parameters:
    ///   - goal: the person's chosen goal, or `nil` on a fresh install. `nil` is
    ///     treated as `.gradualReduction`, matching `RecoveryGoalStore`'s documented
    ///     default, so there is no fourth "you haven't chosen yet" headline.
    ///   - progress: the Progress window report — the source of the daily level.
    ///   - cravings: every recorded craving, for the early-days count.
    ///   - patterns: approved observational findings. Already threshold-gated by
    ///     `PersonalPatternsEngine`; this never re-judges them.
    ///   - firstLoggedDay: the timestamp of the earliest logged entry, or `nil` when
    ///     nothing has been logged. Passed explicitly rather than derived from
    ///     `progress`, whose window is only 14 days and would silently cap the count.
    ///   - reading: an optional Claude reading, for the disclosure sheet only.
    public static func snapshot(goal: RecoveryGoal?,
                                progress: ProgressReport,
                                cravings: [Craving],
                                patterns: PersonalPatternsReport,
                                firstLoggedDay: Date?,
                                reading: String? = nil,
                                plan: ContinuityPlan? = nil,
                                now: Date = Date(),
                                calendar: Calendar = .current) -> PassportSnapshot {

        var facts = Array(candidateFacts(progress: progress, cravings: cravings,
                                         patterns: patterns).prefix(maxFacts))
        // Appended *after* the cap rather than competing for a slot. The pass's three
        // counted facts describe what this person has done; the clinician's is a
        // different claim about a different thing, and dropping one of theirs to make
        // room for it would be the wrong trade.
        if let fact = clinicianPlanFact(plan, calendar: calendar) { facts.append(fact) }

        let headline = PassportCopy.headline(
            mode: goal?.mode ?? .gradualReduction,
            targetDate: goal?.targetDate,
            daysIn: daysIn(firstLoggedDay: firstLoggedDay, now: now, calendar: calendar),
            now: now,
            calendar: calendar)

        return PassportSnapshot(
            headline: headline,
            facts: facts,
            attribution: PassportCopy.attribution,
            emptyBody: facts.isEmpty ? PassportCopy.emptyBody : nil,
            // A reading is only ever *about* facts. With no facts it would be a
            // reading of nothing, so it is dropped rather than shown unanchored.
            reading: facts.isEmpty ? nil : reading?.nonBlank,
            method: PassportCopy.method)
    }

    /// What a clinician agreed, and when they next meet.
    ///
    /// **The one fact on the pass that is not counted.** Everything else here is
    /// arithmetic over the person's own logs; this is quoted from a plan, so its
    /// wording says who set it. `nil` with no active plan, with no clinician name that
    /// survives the safety filter, or when the plan carries neither a target nor a
    /// review date — a fact that would read "Dr Chen agreed:" and then say nothing.
    static func clinicianPlanFact(_ plan: ContinuityPlan?,
                                  calendar: Calendar) -> PassportFact? {
        guard let plan, let clinician = ContinuityAuthority.clinicianName(plan: plan) else { return nil }
        let target = plan.taper?.targetPerDay?.value
        guard target != nil || plan.reviewDate != nil else { return nil }

        return PassportFact(
            kind: .clinicianPlan,
            label: PassportCopy.clinicianPlanLabel(clinician: clinician),
            value: PassportCopy.clinicianPlanValue(target: target),
            detail: plan.reviewDate.map {
                PassportCopy.clinicianPlanReview(date: $0, calendar: calendar)
            },
            expanded: PassportCopy.clinicianPlanExpanded(clinician: clinician, target: target,
                                                         reviewDate: plan.reviewDate,
                                                         calendar: calendar))
    }

    /// Calendar days from the first logged day to today, inclusive. `nil` when
    /// nothing has been logged, so the headline drops the clause instead of
    /// claiming "0 days in".
    static func daysIn(firstLoggedDay: Date?, now: Date, calendar: Calendar) -> Int? {
        guard let firstLoggedDay else { return nil }
        let start = calendar.startOfDay(for: firstLoggedDay)
        let today = calendar.startOfDay(for: now)
        guard let span = calendar.dateComponents([.day], from: start, to: today).day else { return nil }
        return max(1, span + 1)
    }

    // MARK: Candidates, in priority order

    static func candidateFacts(progress: ProgressReport,
                               cravings: [Craving],
                               patterns: PersonalPatternsReport) -> [PassportFact] {
        var facts: [PassportFact] = []
        if let fact = dailyLevelFact(progress.baseline) { facts.append(fact) }
        if let fact = whatYouLeanOnFact(patterns) { facts.append(fact) }
        if let fact = hardestMomentFact(patterns) { facts.append(fact) }
        // Only when neither pattern fact exists — otherwise the pass would state the
        // same craving counts twice in different words.
        if facts.count < 2, let fact = cravingsRecordedFact(cravings) { facts.append(fact) }
        return facts
    }

    /// Gated on `percentBelow != nil`, which is `BaselineComparison`'s own signal
    /// that this week has logged days to average. Reading `recentAverage` without
    /// that gate would render a "no data" zero as a real "0 puffs a day".
    static func dailyLevelFact(_ baseline: BaselineComparison) -> PassportFact? {
        guard baseline.percentBelow != nil else { return nil }
        return PassportFact(
            kind: .dailyLevel,
            label: PassportCopy.dailyLevelLabel,
            value: PassportCopy.dailyLevelValue(recentAverage: baseline.recentAverage),
            detail: PassportCopy.dailyLevelDetail(startingNumber: baseline.baseline),
            expanded: PassportCopy.dailyLevelExpanded(recentAverage: baseline.recentAverage,
                                                      startingNumber: baseline.baseline,
                                                      isEstimate: baseline.isEstimate))
    }

    /// The strongest finding that names an action the person took. The engine has
    /// already ranked `findings`, so "strongest" is simply "first of that kind".
    static func whatYouLeanOnFact(_ patterns: PersonalPatternsReport) -> PassportFact? {
        let finding = patterns.findings.first {
            ($0.kind == .contextIntervention || $0.kind == .planFollowThrough)
                && $0.interventionLabel?.nonBlank != nil
        }
        guard let finding, let action = finding.interventionLabel?.nonBlank else { return nil }
        return PassportFact(
            kind: .whatYouLeanOn,
            label: PassportCopy.whatYouLeanOnLabel,
            value: PassportCopy.capitalizedFirst(action),
            detail: PassportCopy.passedLine(passed: finding.passedCount,
                                            total: finding.totalCount,
                                            contextLabel: finding.contextLabel),
            // The engine's own fuzz-tested sentence — no new claim is minted here.
            expanded: PersonalPatternsCopy.findingSentence(finding))
    }

    static func hardestMomentFact(_ patterns: PersonalPatternsReport) -> PassportFact? {
        let finding = patterns.findings.first {
            $0.kind == .hardestContext && $0.contextLabel.nonBlank != nil
        }
        guard let finding, let context = finding.contextLabel.nonBlank else { return nil }
        return PassportFact(
            kind: .hardestMoment,
            label: PassportCopy.hardestMomentLabel,
            value: PassportCopy.capitalizedFirst(context),
            detail: PassportCopy.passedLine(passed: finding.passedCount,
                                            total: finding.totalCount,
                                            contextLabel: context),
            expanded: PersonalPatternsCopy.findingSentence(finding))
    }

    /// Raw counted cravings. Only resolved ones (`outcome != nil`) are counted —
    /// an abandoned craving has no outcome and must not be scored as either.
    static func cravingsRecordedFact(_ cravings: [Craving]) -> PassportFact? {
        let resolved = cravings.filter { $0.outcome != nil }
        guard !resolved.isEmpty else { return nil }
        let passed = resolved.filter { $0.outcome == .resisted }.count
        return PassportFact(
            kind: .cravingsRecorded,
            label: PassportCopy.cravingsRecordedLabel,
            value: PassportCopy.cravingsRecordedValue(passed: passed, total: resolved.count),
            detail: nil,
            expanded: PassportCopy.cravingsRecordedExpanded(passed: passed, total: resolved.count))
    }
}

/// File-private so a self-contained feature doesn't widen `String`'s surface for
/// the whole module.
private extension String {
    /// `nil` for an empty or whitespace-only string, so a blank label from any
    /// upstream source can never reach the pass as an empty row.
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
