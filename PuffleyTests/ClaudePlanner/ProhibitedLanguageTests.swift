import XCTest
@testable import Puffley

/// The case-insensitive denylist scan (claude-planner-api-contract §5). Proves a
/// representative term from every category is matched, that clean copy passes,
/// and that `firstMatch(inAny:)` scans across strings. Also documents a deviation
/// between the frozen §5 denylist and the shipped term list.
final class ProhibitedLanguageTests: XCTestCase {

    // MARK: - One representative term per category, matched case-insensitively

    func testPredictiveTermMatched() {
        XCTAssertEqual(ProhibitedLanguage.firstMatch(in: "Honestly you WILL CRAVE later tonight."),
                       "you will crave")
    }

    func testCausalTermMatched() {
        XCTAssertEqual(ProhibitedLanguage.firstMatch(in: "Preparing Reduces the urge every time."),
                       "preparing reduces")
    }

    /// CHANGED deliberately. The clinical category is behaviour-based now, so the
    /// bare word "withdrawal" no longer rejects a sentence — it is legitimate in a
    /// cessation product. A clinical claim about THIS person still fails; see
    /// `ClinicalSafetyRuleTests`.
    func testBareClinicalVocabularyNoLongerMatches() {
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: "This is classic WITHDRAWAL."))
        XCTAssertEqual(ProhibitedLanguage.firstMatch(in: "Your withdrawal peaks tonight."), "diagnosis")
    }

    func testShameTermMatched() {
        XCTAssertEqual(ProhibitedLanguage.firstMatch(in: "Basically YOU FAILED this week."),
                       "you failed")
    }

    func testDiagnosticStemMatchesInflections() {
        // "diagnos" stem catches diagnose / diagnosis / diagnostic.
        // Still rejected; the returned identifier is now the rule id rather than
        // the matched stem, because clinical rules match behaviours, not terms.
        XCTAssertEqual(ProhibitedLanguage.firstMatch(in: "Puffley can diagnose you."), "diagnosis")
        XCTAssertEqual(ProhibitedLanguage.firstMatch(in: "Here is a diagnosis."), "diagnosis")
    }

    // MARK: - Clean copy passes

    func testCleanCalmSentenceReturnsNil() {
        XCTAssertNil(ProhibitedLanguage.firstMatch(in:
            "You logged more events in this window than others. You can prepare a short delay and have a cold drink."))
    }

    func testEmptyStringReturnsNil() {
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: ""))
    }

    // MARK: - firstMatch(inAny:) scans across strings, in order

    func testFirstMatchInAnyFindsHitInLaterString() {
        let texts = ["A calm, clean-of-slang sentence.", "Another safe line.", "But this predicts the future."]
        XCTAssertEqual(ProhibitedLanguage.firstMatch(inAny: texts), "predicts")
    }

    func testFirstMatchInAnyReturnsNilWhenAllClean() {
        XCTAssertNil(ProhibitedLanguage.firstMatch(inAny: ["Short delay.", "Cold drink.", "Slow breaths."]))
    }

    func testFirstMatchInAnyReturnsFirstOccurrenceAcrossStrings() {
        // Bare clinical nouns no longer match, so use two term-list hits instead.
        let texts = ["you will crave here", "you failed later"]
        XCTAssertEqual(ProhibitedLanguage.firstMatch(inAny: texts), "you will crave",
                       "the earlier string's hit is returned first")
    }

    // MARK: - §5 lists bare "prevents" and "leads to" (defect fixed)

    /// Contract §5 denylists the causal substrings "prevents" and "leads to"
    /// plainly; the scan now matches both, failing closed on any construction
    /// that could read as a cause/effectiveness claim.
    func testBareCausalTermsFromContractAreMatched() {
        XCTAssertNotNil(ProhibitedLanguage.firstMatch(in: "This prevents it entirely."),
                        "contract §5 lists 'prevents'")
        XCTAssertNotNil(ProhibitedLanguage.firstMatch(in: "The plan leads to a calmer evening."),
                        "contract §5 lists 'leads to'")
    }
}
