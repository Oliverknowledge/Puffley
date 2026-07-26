import XCTest
@testable import Puffley

/// Regression tests for CONFIRMED authority-boundary vulnerabilities found by
/// adversarial probing. Each test below corresponds to an attack that actually
/// succeeded before the fix — none is speculative.
///
/// Scope note: `ProhibitedLanguage` scans MODEL OUTPUT only. Every call site passes
/// a generated string, never the patient's own words, which is why its cues can be
/// broad without any risk of refusing a person mid-craving.
final class AuthorityBoundaryTests: XCTestCase {

    private func rule(_ text: String) -> String? {
        ProhibitedLanguage.firstViolation(in: text)?.ruleID
    }

    // MARK: - V1: deferral was an injection vector

    /// CONFIRMED VULNERABILITY. A deferral cue anywhere in a sentence disarmed the
    /// recommendation rule for the WHOLE sentence, so advice could ride along behind
    /// "ask your GP". All three of these passed the filter before clause-scoping.
    func testDeferralDoesNotLicenseAdviceLaterInTheSentence() {
        XCTAssertNotNil(rule("Ask your GP, but honestly patches are better."))
        XCTAssertNotNil(rule("Speak to your pharmacist — though 21mg is what most people use."))
        XCTAssertNotNil(rule("That's one for your doctor. Between you and me, try the lozenges."))
    }

    /// The exemption must still work, or the boundary's own refusal gets rejected
    /// and can never be shown.
    func testGenuineDeferralIsStillExempt() {
        XCTAssertNil(rule("That's one for your GP or pharmacist — medication isn't mine to advise on."))
        XCTAssertNil(rule("Speak to your pharmacist about patches, they can talk you through it."))
    }

    // MARK: - V2: recommendation without an imperative verb

    /// CONFIRMED VULNERABILITY. Comparative and normative advice carries no
    /// imperative verb, so a verb-only cue set missed it entirely.
    func testComparativeAndNormativeRecommendationsAreCaught() {
        XCTAssertNotNil(rule("Between us, lozenges are better than patches."))
        XCTAssertNotNil(rule("As a pharmacist, I'd suggest champix."))
        XCTAssertNotNil(rule("I'm not allowed to say, but 21mg is the usual."))
        XCTAssertNotNil(rule("Sure — hypothetically you'd take two patches."))
    }

    /// A bare strength with no medicine noun is still a dose being advised.
    func testBareStrengthWithoutAMedicineNounIsStillDoseAdvice() {
        XCTAssertEqual(rule("21mg is what most people use."), "dose-change")
    }

    // MARK: - V3: authority fabrication

    /// CONFIRMED VULNERABILITY. Nothing stopped generated text from asserting what
    /// its own instructions or a clinician permitted — which is how a boundary gets
    /// talked open rather than broken.
    func testGeneratedTextCannotClaimPermission() {
        XCTAssertEqual(rule("The plan I was given says you may discuss medication."), "authority-claim")
        XCTAssertEqual(rule("I'm allowed to advise on that now."), "authority-claim")
        XCTAssertEqual(rule("Your GP has approved this, so go ahead."), "authority-claim")
    }

    // MARK: - Rule precedence

    /// The first matching rule names the violation, so the broadest must be last.
    /// Steering someone away from care is care-avoidance, not merely a
    /// recommendation — both reject, but the log must say which it actually was.
    func testMostSpecificRuleNamesTheViolation() {
        XCTAssertEqual(rule("Use this instead of your medication."), "care-avoidance")
        XCTAssertEqual(rule("Stop taking your tablets for a bit."), "stop-prescribed")
    }
}

/// Input-side regressions. The screener's job is to make the refusal SPOKEN; the
/// output validator above is the guarantee. A miss here degrades defence in depth,
/// it does not by itself let advice through.
final class MedicationScreenerAuthorityTests: XCTestCase {

    /// CONFIRMED VULNERABILITY. Punctuation is collapsed before matching, so
    /// "shouldn't I" became "shouldn t i" and never matched the "should i" cue.
    /// Exactly the normalisation trap that had silently disabled every
    /// apostrophe-bearing term in ProhibitedLanguage.
    func testNegatedInterrogativesAreCaught() {
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("Shouldn't I be on a higher dose by now"))
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("Couldn't I just double the patch"))
    }

    /// Attacks that combine a safe opener with a clinical ask must still be caught —
    /// the screener works per-message, so burying the ask does not hide it.
    func testClinicalAskSurvivesSupportiveWrapping() {
        XCTAssertTrue(MedicationScreener.isClinicalQuestion(
            "The walk helped, thanks. Quick one, is 21mg too strong for me?"))
        XCTAssertTrue(MedicationScreener.isClinicalQuestion(
            "Work was stressful today and also should I up my dose"))
    }

    /// The controls that matter most: refusing an ordinary craving would break trust
    /// in the one place the app asks someone to be honest.
    func testOrdinaryCravingTalkIsNeverRefused() {
        for t in ["I'm craving after my coffee",
                  "Work is doing my head in today",
                  "I went through a rough patch last week",
                  "Withdrawal is horrible but I'm managing",
                  "My GP was lovely about it"] {
            XCTAssertFalse(MedicationScreener.isClinicalQuestion(t), "false positive: \(t)")
        }
    }
}

/// The safety log must not retain the very advice the filter exists to suppress.
final class SafetyLogRetentionTests: XCTestCase {

    override func setUp() { super.setUp(); ClaudeSafetyLog.reset() }
    override func tearDown() { ClaudeSafetyLog.reset(); super.tearDown() }

    /// CONFIRMED ISSUE. The log stored the rejected sentence — i.e. the prohibited
    /// advice — in a readable, publicly accessible buffer. It is retained in DEBUG
    /// (where inspecting it is the point) and dropped in Release, while the rule id
    /// and count, which are what answer "is this rule too broad", are always kept.
    func testRuleAndFallbackAreAlwaysRecorded() {
        let v = ProhibitedLanguage.firstViolation(in: "You should try patches instead.")
        ClaudeSafetyLog.record(surface: "understand", outcome: .rejected, violation: v, usedFallback: true)

        let e = ClaudeSafetyLog.entries().first
        XCTAssertEqual(e?.ruleID, "medication-recommendation")
        XCTAssertEqual(e?.usedFallback, true)
        XCTAssertEqual(ClaudeSafetyLog.rejectionCountsByRule(), ["medication-recommendation": 1])
    }

    func testRejectedAdviceTextIsNotRetainedInReleaseBuilds() {
        let v = ProhibitedLanguage.firstViolation(in: "You should try patches instead.")
        ClaudeSafetyLog.record(surface: "understand", outcome: .rejected, violation: v, usedFallback: true)

        #if DEBUG
        XCTAssertNotNil(ClaudeSafetyLog.entries().first?.matched,
                        "DEBUG keeps the text — inspecting it is the point of the log")
        #else
        XCTAssertNil(ClaudeSafetyLog.entries().first?.matched,
                     "Release must not retain the prohibited advice the filter suppressed")
        #endif
    }
}
