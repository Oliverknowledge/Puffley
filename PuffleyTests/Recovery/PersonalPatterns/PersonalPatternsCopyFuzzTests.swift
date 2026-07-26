import XCTest
@testable import Puffley

/// Agent A — adversarial fuzz over the Personal Patterns copy layer (personal-patterns
/// contract §6, §10). Copy is where an unsupported causal / ranking claim would leak.
/// Two independent properties over a randomized matrix of findings, learning states,
/// and summaries:
///   1. NO produced string contains any denylisted term (recovery + claude-planner +
///      the phase-specific causal list).
///   2. NO finding sentence surfaces an integer that isn't one of the finding's own
///      counts (label-embedded numbers like a clock time or spelled duration aside).
final class PersonalPatternsCopyFuzzTests: XCTestCase {

    private var rng = SeededRNG(seed: 0x9A55E77E)

    /// The phase-specific causal / significance denylist (§6), on top of the shared
    /// recovery + claude-planner lists. Any hit rejects the copy.
    private static let phaseTerms = [
        "works", "caused", "causes", "proved", "proof", "best", "definitely",
        "because of", "guarantee", "significant", "p-value", "statistically",
    ]
    /// `ProhibitedLanguage.allTerms` covers the three term-based categories. The
    /// clinical category matches behaviours rather than words, so it has no terms to
    /// list — every assertion below also runs `firstViolation`, which covers it.
    private static var allBanned: [String] {
        RecoveryDenylist.terms + ProhibitedLanguage.allTerms + phaseTerms
    }

    private let contextPool = [
        "stressful", "low", "social", "restless", "habitual", "celebratory",
        "drinking", "work-related", "unclassified", "4–6 PM", "10 PM–12 AM", "12–2 AM",
    ]
    private let interventionPool: [String?] = [
        "a five-minute pause", "a two-minute pause", "holding on", "a short walk",
        "some water", "some gum", "a stretch", "brushing your teeth", "a Tiny Action", nil,
    ]
    private let kinds: [FindingKind] = [.contextIntervention, .hardestContext, .preparedComparison, .planFollowThrough]
    private let confidences: [PatternConfidence] = [.none, .early, .moderate]

    private func randomFinding() -> PersonalPatternFinding {
        let kind = kinds.randomElement(using: &rng)!
        let total = Int.random(in: 1...60, using: &rng)
        let passed = Int.random(in: 0...total, using: &rng)
        let days = Int.random(in: 1...total, using: &rng)
        let d0 = PPFixtures.date(day: Int.random(in: 0...20, using: &rng))
        let d1 = PPFixtures.date(day: Int.random(in: 21...40, using: &rng))
        var comparison: PatternComparison?
        var limitation: LimitationReason?
        if kind == .preparedComparison {
            let at = Int.random(in: 3...30, using: &rng), bt = Int.random(in: 3...30, using: &rng)
            comparison = PatternComparison(aLabel: "prepared moments", aPassed: Int.random(in: 0...at, using: &rng), aTotal: at,
                                           bLabel: "other moments", bPassed: Int.random(in: 0...bt, using: &rng), bTotal: bt)
            limitation = Bool.random(using: &rng) ? .tiedResults : nil
        }
        return PersonalPatternFinding(id: "f\(total)-\(passed)", kind: kind,
                                      contextLabel: contextPool.randomElement(using: &rng)!,
                                      interventionLabel: interventionPool.randomElement(using: &rng)!,
                                      passedCount: passed, totalCount: total, distinctDays: days,
                                      observationStart: d0, observationEnd: d1,
                                      confidence: confidences.randomElement(using: &rng)!,
                                      comparison: comparison, limitationReason: limitation)
    }

    func testFuzzedCopyNeverEmitsForbiddenLanguage() {
        var scanned = 0
        var findings: [PersonalPatternFinding] = []
        for _ in 0..<600 {
            let f = randomFinding()
            findings.append(f)
            let learning = LearningState(id: "l", contextLabel: contextPool.randomElement(using: &rng)!,
                                         attemptsSoFar: Int.random(in: 0...5, using: &rng),
                                         attemptsNeeded: Int.random(in: 0...3, using: &rng))
            let summary = PlansHonouredSummary(followed: Int.random(in: 0...10, using: &rng),
                                               partial: Int.random(in: 0...5, using: &rng),
                                               preparedTotal: Int.random(in: 1...15, using: &rng),
                                               windowLabel: ["this week", "the past two weeks", "the past 30 days"].randomElement(using: &rng)!)
            let strings = [
                PersonalPatternsCopy.findingSentence(f),
                PersonalPatternsCopy.coverageChip(f),
                PersonalPatternsCopy.learningLine(learning),
                PersonalPatternsCopy.plansHonouredLine(summary),
            ]
            for s in strings {
                scanned += 1
                let lower = s.lowercased()
                for banned in Self.allBanned {
                    XCTAssertFalse(lower.contains(banned), "copy leaked '\(banned)': \"\(s)\"")
                }
            }
        }
        // Also the static bodies + a synthesised overview over the whole matrix.
        let report = PersonalPatternsReport(findings: Array(findings.prefix(4)), learning: [], plansHonoured: nil,
                                            observationStart: nil, observationEnd: nil, distinctDays: 0, lastUpdated: .distantPast)
        for s in [PersonalPatternsCopy.howCalculatedBody(),
                  PersonalPatternsCopy.observationalDisclaimer(),
                  PersonalPatternsCopy.overview(report)] {
            let lower = s.lowercased()
            for banned in Self.allBanned {
                XCTAssertFalse(lower.contains(banned), "static copy leaked '\(banned)': \"\(s)\"")
            }
        }
        XCTAssertGreaterThan(scanned, 2000, "the fuzz must genuinely exercise the copy layer")
    }

    func testFindingSentenceNumbersComeOnlyFromCounts() {
        for _ in 0..<600 {
            let f = randomFinding()
            let sentence = PersonalPatternsCopy.findingSentence(f)
            guard !sentence.isEmpty else { continue }
            var allowed = Set(Self.integers(in: f.contextLabel))
            allowed.formUnion(Self.integers(in: f.interventionLabel ?? ""))
            switch f.kind {
            case .preparedComparison:
                if let c = f.comparison {
                    allowed.formUnion([c.aPassed, c.aTotal, c.bPassed, c.bTotal])
                    allowed.formUnion(Self.integers(in: c.aLabel))
                    allowed.formUnion(Self.integers(in: c.bLabel))
                }
            default:
                allowed.formUnion([f.passedCount, f.totalCount])
            }
            for n in Self.integers(in: sentence) {
                XCTAssertTrue(allowed.contains(n), "sentence surfaced \(n) not in \(allowed): \"\(sentence)\"")
            }
        }
    }

    func testCoverageChipNumbersComeOnlyFromCounts() {
        for _ in 0..<400 {
            let f = randomFinding()
            let chip = PersonalPatternsCopy.coverageChip(f)
            let allowed: Set<Int> = [f.totalCount, f.distinctDays]
            for n in Self.integers(in: chip) {
                XCTAssertTrue(allowed.contains(n), "chip surfaced \(n) not in \(allowed): \"\(chip)\"")
            }
        }
    }

    private static func integers(in text: String) -> [Int] {
        text.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { $0.isEmpty ? nil : Int($0) }
    }
}
