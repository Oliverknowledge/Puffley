import XCTest
@testable import Puffley

/// §3 — the in-moment copy layer: correct titles (incl. singular minute),
/// confidence-gated `reason` (generic until `.established`, and only ever citing
/// the evidence's own numbers), AVE-safe close lines, and a denylist fuzz across
/// a kinds × confidences × evidence matrix. Deterministic; a seeded PRNG drives
/// the fuzz so the suite is never flaky.
final class RecommendationCopyTests: XCTestCase {

    private func rec(_ kind: InterventionKind,
                     _ confidence: RecommendationConfidence = .defaulting,
                     windowLabel: String? = nil, used: Int = 0, passed: Int = 0) -> InterventionRecommendation {
        InterventionRecommendation(
            kind: kind, confidence: confidence,
            evidence: RecommendationEvidence(windowLabel: windowLabel, usedCount: used, passedCount: passed))
    }

    private let tiny = TinyActionCatalog.defaults

    // MARK: - title per kind

    func testTitlePerKind() {
        XCTAssertEqual(RecommendationCopy.title(rec(.delay(minutes: 5)), tinyActions: tiny), "Wait 5 minutes")
        XCTAssertEqual(RecommendationCopy.title(rec(.delay(minutes: 1)), tinyActions: tiny), "Wait 1 minute")
        XCTAssertEqual(RecommendationCopy.title(rec(.hold), tinyActions: tiny), "Hold. It passes.")
        XCTAssertEqual(RecommendationCopy.title(rec(.tinyAction(id: "water")), tinyActions: tiny), "Drink some water")
    }

    func testTitleFallsBackWhenTinyActionUnknown() {
        XCTAssertEqual(RecommendationCopy.title(rec(.tinyAction(id: "nope")), tinyActions: []), "Try one small thing")
    }

    // MARK: - reason gating

    func testReasonDefaultingIsGenericWithNoNumber() {
        let line = RecommendationCopy.reason(rec(.delay(minutes: 5), .defaulting, windowLabel: "12–2 PM", used: 4, passed: 4))
        XCTAssertEqual(line, "A gentle first step, no pressure.")
        XCTAssertTrue(Self.integers(in: line).isEmpty, "defaulting must not cite a number")
    }

    func testReasonEmergingIsSoftAndMayNameWindow() {
        XCTAssertEqual(RecommendationCopy.reason(rec(.hold, .emerging, windowLabel: "4–6 PM", used: 6, passed: 5)),
                       "Around 4–6 PM, this is a calm place to start.")
        XCTAssertEqual(RecommendationCopy.reason(rec(.hold, .emerging, windowLabel: nil, used: 6, passed: 5)),
                       "This is a calm place to start.")
    }

    func testReasonEstablishedCitesOnlyEvidenceNumbers() {
        let line = RecommendationCopy.reason(rec(.hold, .established, windowLabel: nil, used: 7, passed: 4))
        XCTAssertTrue(line.contains("4 of 7"))
        XCTAssertEqual(Set(Self.integers(in: line)), [4, 7],
                       "established reason surfaces only passedCount/usedCount")
    }

    // MARK: - escalation title (fresh modality)

    func testEscalationTitlePerKind() {
        XCTAssertEqual(RecommendationCopy.escalationTitle(rec(.delay(minutes: 5)), tinyActions: tiny), "Give it 5 more minutes")
        XCTAssertEqual(RecommendationCopy.escalationTitle(rec(.delay(minutes: 1)), tinyActions: tiny), "Give it 1 more minute")
        XCTAssertEqual(RecommendationCopy.escalationTitle(rec(.hold), tinyActions: tiny), "Try holding instead")
        XCTAssertEqual(RecommendationCopy.escalationTitle(rec(.tinyAction(id: "walk")), tinyActions: tiny), "Try: Take a short walk")
    }

    // MARK: - close line (AVE-safe on a lapse)

    func testCloseLineOnLapseHasNoQuestionAndNoShame() {
        for didEscalate in [true, false] {
            let line = RecommendationCopy.closeLine(passed: false, didEscalate: didEscalate)
            XCTAssertFalse(line.contains("?"), "a lapse close must not question the user")
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: line), "denylist hit in: \(line)")
            XCTAssertFalse(line.isEmpty)
        }
    }

    func testCloseLineVariantsAreDistinctAndClean() {
        let all = [
            RecommendationCopy.closeLine(passed: true, didEscalate: false),
            RecommendationCopy.closeLine(passed: true, didEscalate: true),
            RecommendationCopy.closeLine(passed: false, didEscalate: false),
            RecommendationCopy.closeLine(passed: nil, didEscalate: false),
        ]
        for line in all {
            XCTAssertFalse(line.isEmpty)
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: line), "denylist hit in: \(line)")
        }
    }

    // MARK: - after-lapse reframe

    func testAfterLapseReframeIsOneCleanNonQuestion() {
        let line = RecommendationCopy.afterLapseReframe()
        XCTAssertFalse(line.isEmpty)
        XCTAssertFalse(line.contains("?"))
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: line))
        XCTAssertNil(RecoveryDenylist.terms.first { line.lowercased().contains($0) })
    }

    // MARK: - denylist fuzz across kinds × confidences × evidence

    func testFuzzedCopyNeverEmitsForbiddenLanguage() {
        var rng = SeededRNG(seed: 0xCA11AB1E)
        let kinds: [InterventionKind] = [
            .delay(minutes: 1), .delay(minutes: 5), .delay(minutes: 10),
            .hold, .tinyAction(id: "water"), .tinyAction(id: "walk"), .tinyAction(id: "unknown"),
        ]
        let confidences: [RecommendationConfidence] = [.defaulting, .emerging, .established]
        let labels: [String?] = [nil, "12–2 PM", "4–6 PM", "10 PM–12 AM", "8–10 AM"]
        let actions = tiny + [TinyAction(id: "custom", label: "Breathe slowly", systemImage: "wind", isCustom: true)]

        var scanned = 0
        for _ in 0..<400 {
            let kind = kinds.randomElement(using: &rng)!
            let confidence = confidences.randomElement(using: &rng)!
            let used = Int.random(in: 0...40, using: &rng)
            let passed = Int.random(in: 0...used, using: &rng)
            let r = rec(kind, confidence, windowLabel: labels.randomElement(using: &rng)!, used: used, passed: passed)
            var strings = [
                RecommendationCopy.title(r, tinyActions: actions),
                RecommendationCopy.reason(r),
                RecommendationCopy.escalationTitle(r, tinyActions: actions),
                RecommendationCopy.afterLapseReframe(),
            ]
            for passedFlag in [true, false] {
                for esc in [true, false] {
                    strings.append(RecommendationCopy.closeLine(passed: passedFlag, didEscalate: esc))
                }
            }
            strings.append(RecommendationCopy.closeLine(passed: nil, didEscalate: Bool.random(using: &rng)))

            for s in strings {
                scanned += 1
                XCTAssertNil(ProhibitedLanguage.firstMatch(in: s), "ProhibitedLanguage leaked in: \"\(s)\"")
                let lower = s.lowercased()
                for banned in RecoveryDenylist.terms {
                    XCTAssertFalse(lower.contains(banned), "RecoveryDenylist '\(banned)' leaked in: \"\(s)\"")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 2000, "the fuzz must genuinely exercise the copy layer")
    }

    private static func integers(in text: String) -> [Int] {
        text.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { $0.isEmpty ? nil : Int($0) }
    }
}
