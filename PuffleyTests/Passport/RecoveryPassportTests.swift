import XCTest
@testable import Puffley

/// The Recovery Passport's guarantees, in one suite.
///
/// Four properties are load-bearing and each has its own MARK below:
/// 1. **The Wallet discipline** — never more than three facts on the face.
/// 2. **No invented numbers** — every number a fact shows traces to an input, and a
///    fact is absent (never zeroed, never a placeholder) when its data is absent.
/// 3. **One honest empty state** — zero data yields exactly one dignified sentence.
/// 4. **No causal / improvement / certainty language** — the whole copy surface is
///    scanned against the same denylist `NoImprovementClaimTests` enforces, plus the
///    percentage and confidence-score bans this feature adds.
final class RecoveryPassportTests: XCTestCase {

    // MARK: Fixtures

    private let now = Date(timeIntervalSince1970: 1_721_200_000)   // ~2024-07-17

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    private func baseline(recentAverage: Int = 12, baseline: Int = 20,
                          percentBelow: Int? = 40, isEstimate: Bool = false) -> BaselineComparison {
        BaselineComparison(baseline: baseline, recentAverage: recentAverage,
                           percentBelow: percentBelow, isEstimate: isEstimate)
    }

    private func progress(_ comparison: BaselineComparison) -> ProgressReport {
        ProgressReport(days: [], weeklyChange: .notEnoughHistory, baseline: comparison,
                       trend: .insufficient, hasEnoughForChart: false,
                       containsEstimates: false, accessibilitySummary: "")
    }

    private func finding(kind: FindingKind, context: String, intervention: String?,
                         passed: Int, total: Int) -> PersonalPatternFinding {
        PersonalPatternFinding(
            id: "\(kind.rawValue)|\(context)|\(intervention ?? "")",
            kind: kind, contextLabel: context, interventionLabel: intervention,
            passedCount: passed, totalCount: total, distinctDays: 5,
            observationStart: now.addingTimeInterval(-1_000_000), observationEnd: now,
            confidence: .moderate)
    }

    private func patterns(_ findings: [PersonalPatternFinding]) -> PersonalPatternsReport {
        PersonalPatternsReport(findings: findings, learning: [], plansHonoured: nil,
                               observationStart: now.addingTimeInterval(-1_000_000),
                               observationEnd: now, distinctDays: 5, lastUpdated: now)
    }

    private func craving(outcome: CravingOutcome?, minutesAgo: Int = 60) -> Craving {
        let started = now.addingTimeInterval(TimeInterval(-minutesAgo * 60))
        return Craving(timestamp: started, delayMinutes: 5, startedAt: started,
                       endedAt: started.addingTimeInterval(300), outcome: outcome)
    }

    private func snapshot(goal: RecoveryGoal? = RecoveryGoal(mode: .gradualReduction),
                          comparison: BaselineComparison? = nil,
                          cravings: [Craving] = [],
                          findings: [PersonalPatternFinding] = [],
                          firstLoggedDay: Date? = nil,
                          reading: String? = nil) -> PassportSnapshot {
        PassportBuilder.snapshot(
            goal: goal,
            progress: progress(comparison ?? baseline()),
            cravings: cravings,
            patterns: patterns(findings),
            firstLoggedDay: firstLoggedDay,
            reading: reading,
            now: now, calendar: calendar)
    }

    private var interventionFinding: PersonalPatternFinding {
        finding(kind: .contextIntervention, context: "work",
                intervention: "a five-minute pause", passed: 6, total: 9)
    }

    private var hardestFinding: PersonalPatternFinding {
        finding(kind: .hardestContext, context: "evening", intervention: nil, passed: 2, total: 7)
    }

    /// Every state the pass can be in — the matrix the denylist scan runs over.
    private var allSnapshots: [PassportSnapshot] {
        var out: [PassportSnapshot] = []

        let goals: [RecoveryGoal?] = [
            nil,
            RecoveryGoal(mode: .gradualReduction),
            RecoveryGoal(mode: .zeroByDate),
            RecoveryGoal(mode: .zeroByDate, targetDate: calendar.date(byAdding: .day, value: 18, to: now)),
            RecoveryGoal(mode: .zeroByDate, targetDate: now),
            RecoveryGoal(mode: .zeroByDate, targetDate: calendar.date(byAdding: .day, value: -3, to: now)),
            RecoveryGoal(mode: .zeroByDate, targetDate: calendar.date(byAdding: .day, value: 1, to: now)),
            RecoveryGoal(mode: .relapsePrevention),
            RecoveryGoal(mode: .relapsePrevention, targetDate: now),
            RecoveryGoal(mode: .relapsePrevention, targetDate: calendar.date(byAdding: .day, value: -1, to: now)),
            RecoveryGoal(mode: .relapsePrevention, targetDate: calendar.date(byAdding: .day, value: -24, to: now)),
        ]
        let comparisons = [
            baseline(),
            baseline(recentAverage: 1, baseline: 1),
            baseline(recentAverage: 0, baseline: 0, percentBelow: 0),
            baseline(recentAverage: 12, baseline: 20, percentBelow: 40, isEstimate: true),
            baseline(recentAverage: 0, baseline: 0, percentBelow: nil),
        ]
        let findingSets: [[PersonalPatternFinding]] = [
            [], [interventionFinding], [hardestFinding], [interventionFinding, hardestFinding],
            [finding(kind: .planFollowThrough, context: "social",
                     intervention: "stepping away", passed: 1, total: 1)],
        ]
        let cravingSets: [[Craving]] = [
            [], [craving(outcome: .resisted)],
            [craving(outcome: .gaveIn), craving(outcome: .gaveIn, minutesAgo: 200)],
            [craving(outcome: nil)],
        ]
        let firstDays: [Date?] = [nil, now, calendar.date(byAdding: .day, value: -23, to: now)]

        for goal in goals {
            for comparison in comparisons {
                for findings in findingSets {
                    for cravings in cravingSets {
                        for first in firstDays {
                            out.append(snapshot(goal: goal, comparison: comparison,
                                                cravings: cravings, findings: findings,
                                                firstLoggedDay: first,
                                                reading: "A reading."))
                        }
                    }
                }
            }
        }
        return out
    }

    private func allStrings(_ s: PassportSnapshot) -> [String] {
        var out = [s.headline, s.attribution, s.method]
        if let emptyBody = s.emptyBody { out.append(emptyBody) }
        for fact in s.facts {
            out.append(contentsOf: [fact.label, fact.value, fact.expanded,
                                    PassportCopy.factAccessibilityLabel(fact)])
            if let detail = fact.detail { out.append(detail) }
        }
        return out
    }

    // MARK: 1 — the Wallet discipline

    func testNeverMoreThanThreeFactsInAnyState() {
        for snapshot in allSnapshots {
            XCTAssertLessThanOrEqual(snapshot.facts.count, PassportBuilder.maxFacts,
                                     "the primary face must never exceed three facts")
        }
    }

    func testFactsAreDistinctKinds() {
        for snapshot in allSnapshots {
            let kinds = snapshot.facts.map(\.kind)
            XCTAssertEqual(Set(kinds).count, kinds.count,
                           "each fact must speak to a different axis — no repeats")
        }
    }

    func testTheFullestStateShowsTheThreeIntendedFacts() {
        let s = snapshot(cravings: [craving(outcome: .resisted)],
                         findings: [interventionFinding, hardestFinding],
                         firstLoggedDay: calendar.date(byAdding: .day, value: -23, to: now))
        XCTAssertEqual(s.facts.map(\.kind), [.dailyLevel, .whatYouLeanOn, .hardestMoment])
    }

    /// The early-days stand-in only appears when the patterns engine has not yet
    /// earned a finding — otherwise the pass would state craving counts twice.
    func testCravingCountIsSuppressedOncePatternsExist() {
        let withPatterns = snapshot(cravings: [craving(outcome: .resisted)],
                                    findings: [interventionFinding, hardestFinding])
        XCTAssertFalse(withPatterns.facts.contains { $0.kind == .cravingsRecorded })

        let withoutPatterns = snapshot(cravings: [craving(outcome: .resisted)])
        XCTAssertEqual(withoutPatterns.facts.map(\.kind), [.dailyLevel, .cravingsRecorded])
    }

    // MARK: 2 — no invented numbers

    func testDailyLevelIsAbsentWhenThereAreNoLoggedDaysToAverage() {
        let s = snapshot(comparison: baseline(recentAverage: 0, baseline: 0, percentBelow: nil))
        XCTAssertFalse(s.facts.contains { $0.kind == .dailyLevel },
                       "a 'no data' zero must never render as '0 puffs a day'")
    }

    func testDailyLevelUsesTheEngineNumbersVerbatim() throws {
        let s = snapshot(comparison: baseline(recentAverage: 12, baseline: 20))
        let fact = try XCTUnwrap(s.facts.first { $0.kind == .dailyLevel })
        XCTAssertEqual(fact.label, "Puffs a day", "the unit must be stated explicitly")
        XCTAssertEqual(fact.value, "About 12")
        XCTAssertEqual(fact.detail, "Your starting number was 20 puffs a day.")
    }

    /// A zero starting number is unknown, not zero — the comparison line must vanish
    /// rather than claim "You started at 0 a day."
    func testStartingNumberLineIsAbsentWhenThereIsNoBaseline() throws {
        let s = snapshot(comparison: baseline(recentAverage: 5, baseline: 0, percentBelow: 0))
        let fact = try XCTUnwrap(s.facts.first { $0.kind == .dailyLevel })
        XCTAssertNil(fact.detail)
    }

    func testPatternFactsCarryTheFindingsOwnCounts() throws {
        let s = snapshot(findings: [interventionFinding, hardestFinding])

        let lean = try XCTUnwrap(s.facts.first { $0.kind == .whatYouLeanOn })
        XCTAssertEqual(lean.value, "A five-minute pause")
        XCTAssertEqual(lean.detail, "The craving passed in 6 of 9 recorded work moments.")
        XCTAssertEqual(lean.expanded, PersonalPatternsCopy.findingSentence(interventionFinding),
                       "the expanded sentence must be the engine's own, not a new claim")

        let hardest = try XCTUnwrap(s.facts.first { $0.kind == .hardestMoment })
        XCTAssertEqual(hardest.value, "Evening")
        XCTAssertEqual(hardest.detail, "The craving passed in 2 of 7 recorded evening moments.")
    }

    func testUnresolvedCravingsAreNotCountedEitherWay() throws {
        let s = snapshot(cravings: [craving(outcome: .resisted),
                                    craving(outcome: .gaveIn, minutesAgo: 200),
                                    craving(outcome: nil, minutesAgo: 300)])
        let fact = try XCTUnwrap(s.facts.first { $0.kind == .cravingsRecorded })
        XCTAssertEqual(fact.value, "1 of 2 passed", "an abandoned craving has no outcome")
    }

    func testCravingFactIsAbsentWhenNothingIsResolved() {
        let s = snapshot(cravings: [craving(outcome: nil)])
        XCTAssertFalse(s.facts.contains { $0.kind == .cravingsRecorded })
    }

    func testDaysInCountsFromTheFirstLoggedDayInclusive() {
        XCTAssertEqual(PassportBuilder.daysIn(firstLoggedDay: now, now: now, calendar: calendar), 1)
        XCTAssertEqual(
            PassportBuilder.daysIn(firstLoggedDay: calendar.date(byAdding: .day, value: -23, to: now),
                                   now: now, calendar: calendar), 24)
        XCTAssertNil(PassportBuilder.daysIn(firstLoggedDay: nil, now: now, calendar: calendar))
    }

    func testHeadlineOmitsTheDayClauseWhenNothingHasBeenLogged() {
        XCTAssertEqual(snapshot(firstLoggedDay: nil).headline, "You're cutting down gradually.")
        XCTAssertEqual(snapshot(firstLoggedDay: now).headline,
                       "You're cutting down gradually — 1 day in.")
    }

    func testHeadlineCoversEveryGoalMode() throws {
        // The date itself is locale-formatted, so assert the sentence around it
        // rather than pinning a spelling that changes with the test runner's locale.
        let quitDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 18, to: now))
        let countdown = snapshot(goal: RecoveryGoal(mode: .zeroByDate, targetDate: quitDay)).headline
        XCTAssertTrue(countdown.hasPrefix("You're heading to zero by "), countdown)
        XCTAssertTrue(countdown.hasSuffix(" — 18 days to go."), countdown)
        XCTAssertTrue(countdown.contains(PassportCopy.dayMonth(quitDay, calendar: calendar)), countdown)

        XCTAssertEqual(snapshot(goal: RecoveryGoal(mode: .zeroByDate, targetDate: now)).headline,
                       "You're heading to zero — today is your quit day.")
        XCTAssertEqual(snapshot(goal: RecoveryGoal(mode: .zeroByDate)).headline,
                       "You're heading to zero — pick your quit day when you're ready.")
        XCTAssertEqual(snapshot(goal: RecoveryGoal(mode: .relapsePrevention, targetDate: now)).headline,
                       "You stopped today.")
        XCTAssertEqual(snapshot(goal: RecoveryGoal(mode: .relapsePrevention)).headline,
                       "You're staying off, one day at a time.")
    }

    /// A fresh install has no stored goal; the app's documented default is gradual
    /// reduction, so there must be no fourth "you haven't chosen yet" headline.
    func testNoGoalFallsBackToTheGradualHeadline() {
        XCTAssertEqual(snapshot(goal: nil, firstLoggedDay: now).headline,
                       snapshot(goal: RecoveryGoal(mode: .gradualReduction), firstLoggedDay: now).headline)
    }

    // MARK: 3 — one honest empty state

    func testBrandNewUserGetsExactlyOneDignifiedSentenceAndNoFactSkeleton() {
        let s = snapshot(goal: nil,
                         comparison: baseline(recentAverage: 0, baseline: 0, percentBelow: nil),
                         firstLoggedDay: nil)
        XCTAssertTrue(s.isEmpty)
        XCTAssertTrue(s.facts.isEmpty, "no placeholder rows")
        XCTAssertEqual(s.emptyBody, PassportCopy.emptyBody)
        XCTAssertEqual(s.headline, "You're cutting down gradually.")
    }

    /// `emptyBody` is the *only* empty-state affordance, so the view can never stack
    /// several "no data" messages the way the Learn tab does.
    func testEmptyBodyIsPresentExactlyWhenThereAreNoFacts() {
        for snapshot in allSnapshots {
            XCTAssertEqual(snapshot.emptyBody != nil, snapshot.facts.isEmpty)
        }
    }

    /// A reading is an interpretation *of* facts. With none, it would be unanchored.
    func testReadingIsDroppedWhenThereAreNoFacts() {
        let s = snapshot(comparison: baseline(recentAverage: 0, baseline: 0, percentBelow: nil),
                         reading: "A reading with nothing to read.")
        XCTAssertNil(s.reading)
    }

    func testReadingIsCarriedThroughWhenThereAreFacts() {
        XCTAssertEqual(snapshot(reading: "A reading.").reading, "A reading.")
        XCTAssertNil(snapshot(reading: "   ").reading, "a blank reading is not a reading")
    }

    // MARK: 4 — the copy guarantees

    /// The `NoImprovementClaimTests` denylist, plus the terms this feature bans:
    /// certainty language and anything that reads as a clinical or comparative claim.
    private let denylist = [
        "disappeared", "went down", "went up", "improved", "improve", "beat", "cured",
        "no longer", "graduated", "because of", "thanks to", "trend", "decreased", "reduced",
        "fewer", "better", "worse", "success rate", "proven", "proves", "guarantee",
        "definitely", "certainly", "always works", "on track", "streak",
    ]

    /// Scans every string the matrix can emit and reports the offending
    /// (term, text) pairs in one assertion — a per-term `XCTAssert` over ~50k strings
    /// would dominate the suite's runtime for no extra signal.
    private func violations(of terms: [String], in strings: [String]) -> [String] {
        var found: [String] = []
        for text in strings {
            let lowered = text.lowercased()
            for term in terms where lowered.contains(term) {
                found.append("'\(term)' in \"\(text)\"")
            }
        }
        return found
    }

    private var everyEmittableString: [String] {
        allSnapshots.flatMap(allStrings)
    }

    func testNoStateEmitsCausalImprovementOrCertaintyLanguage() {
        let strings = everyEmittableString
        XCTAssertGreaterThan(strings.count, 500, "the matrix must actually be exercised")
        XCTAssertEqual(violations(of: denylist, in: strings), [],
                       "Passport copy made a claim the evidence does not support")
    }

    /// The engine owns every number, so the pass shows counts — never a derived
    /// percentage or a confidence score. `%` must not appear anywhere.
    func testNoPercentagesOrConfidenceScoresAnywhere() {
        XCTAssertEqual(violations(of: ["%", "confidence", "score", "likelihood", "probability"],
                                  in: everyEmittableString), [])
    }

    /// Standalone-first: nothing on the pass may name, imply, or leave a hole for a
    /// clinician. If any of these words can appear, the design has a visible
    /// clinician-shaped gap when unpaired.
    func testNothingReferencesAClinicianOrAnAbsentThirdParty() {
        let thirdPartyTerms = ["clinician", "clinic", "doctor", "nurse", "practitioner",
                               "your team", "share with", "not connected", "connect your",
                               "review date", "prescriber", "appointment"]
        XCTAssertEqual(violations(of: thirdPartyTerms, in: everyEmittableString), [],
                       "the pass must be complete with nobody else attached")
    }

    /// The daily number is puffs, and the pass says so.
    func testTheDailyNumberIsLabelledInPuffs() throws {
        let fact = try XCTUnwrap(snapshot().facts.first { $0.kind == .dailyLevel })
        XCTAssertTrue(fact.label.lowercased().contains("puffs"))
        XCTAssertTrue(fact.expanded.lowercased().contains("puff"))
    }

    /// The locked lexicon (commit 2cdab27): one name everywhere — today's limit /
    /// tomorrow's limit / starting number — replacing target, pace, baseline,
    /// allowance and friends. The Passport shows an *observed average*, never a
    /// limit, so it must not borrow the limit vocabulary either.
    func testCopyUsesOnlyTheLockedLexicon() {
        let retiredTerms = ["target", "goal number", "pace", "baseline", "allowance", "quota"]
        XCTAssertEqual(violations(of: retiredTerms, in: everyEmittableString), [],
                       "the taper origin is the 'starting number'; the daily cap is a 'limit'")
    }

    /// The starting number is named and carries its unit — the exact defect the
    /// lexicon commit fixed elsewhere (a count with no stated unit).
    func testStartingNumberIsNamedAndCarriesItsUnit() throws {
        let fact = try XCTUnwrap(snapshot().facts.first { $0.kind == .dailyLevel })
        let detail = try XCTUnwrap(fact.detail)
        XCTAssertTrue(detail.contains("starting number"), detail)
        XCTAssertTrue(detail.contains("puffs a day"), detail)
        XCTAssertTrue(fact.expanded.contains("starting number"), fact.expanded)
    }

    /// Singular/plural on the unit, so a starting number of 1 does not read "1 puffs".
    func testUnitPluralisesWithTheStartingNumber() {
        XCTAssertEqual(PassportCopy.dailyLevelDetail(startingNumber: 1),
                       "Your starting number was 1 puff a day.")
        XCTAssertNil(PassportCopy.dailyLevelDetail(startingNumber: 0))
    }

    func testEveryFactHasANonEmptyLabelValueAndExpandedSentence() {
        for snapshot in allSnapshots {
            for fact in snapshot.facts {
                XCTAssertFalse(fact.label.isEmpty)
                XCTAssertFalse(fact.value.isEmpty)
                XCTAssertFalse(fact.expanded.isEmpty)
                XCTAssertNotEqual(fact.detail, "", "a detail line is nil or real, never blank")
            }
        }
    }

    func testAccessibilityLabelReadsAsOneSentencePerFact() throws {
        let fact = try XCTUnwrap(snapshot().facts.first { $0.kind == .dailyLevel })
        XCTAssertEqual(PassportCopy.factAccessibilityLabel(fact),
                       "Puffs a day: About 12. Your starting number was 20 puffs a day.")
    }

    // MARK: Preview fixtures stay truthful

    #if DEBUG
    func testPreviewFixturesMatchTheBuildersRules() {
        XCTAssertEqual(PassportPreview.full.facts.map(\.kind),
                       [.dailyLevel, .whatYouLeanOn, .hardestMoment])
        XCTAssertEqual(PassportPreview.earlyDays.facts.map(\.kind), [.dailyLevel, .cravingsRecorded])
        XCTAssertTrue(PassportPreview.empty.isEmpty)
        XCTAssertNil(PassportPreview.empty.reading, "the empty pass drops its reading")
        XCTAssertNotNil(PassportPreview.full.reading)
    }
    #endif
}
