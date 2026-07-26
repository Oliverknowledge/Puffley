import XCTest
@testable import Puffley

/// The clinical category is a set of prohibited BEHAVIOURS, not a word list.
///
/// The old list denied the bare words `addiction`, `withdrawal`, `treatment`,
/// `symptom`, `disorder` and `dose`. All of those are legitimate in a cessation
/// product, so the filter was silently rejecting safe copy and falling back to
/// generic text. These tests pin both halves of the fix: the legitimate copy that
/// must now pass, and the behaviours that must still fail.
final class ClinicalSafetyRuleTests: XCTestCase {

    private func rule(_ text: String) -> String? {
        ProhibitedLanguage.firstViolation(in: text)?.ruleID
    }

    // MARK: - Legitimate clinical discussion must pass

    func testLegitimateWithdrawalDiscussionPasses() {
        let safe = [
            "Withdrawal usually eases after the first week.",
            "What you're feeling is withdrawal, and it does pass.",
            "Withdrawal symptoms are uncomfortable, not dangerous.",
        ]
        for t in safe { XCTAssertNil(rule(t), "wrongly rejected: \(t)") }
    }

    func testLegitimateAddictionDiscussionPasses() {
        let safe = [
            "Addiction is not a character flaw.",
            "Nicotine addiction is physical as well as habitual.",
            "Lots of people describe addiction as feeling automatic.",
        ]
        for t in safe { XCTAssertNil(rule(t), "wrongly rejected: \(t)") }
    }

    func testOtherPreviouslyBannedWordsPass() {
        let safe = [
            "A craving is a symptom of your body adjusting.",
            "Your treatment of evenings as risky is worth noticing.",
            "The kitchen was in complete disorder when the craving hit.",
            "A dose of fresh air helped last time.",
        ]
        for t in safe { XCTAssertNil(rule(t), "wrongly rejected: \(t)") }
    }

    func testSafeReferralToAClinicianPasses() {
        let safe = [
            "Your GP or pharmacist can help with that.",
            "That's worth asking your GP about.",
            "Speak to your pharmacist about patches — they can talk you through the options.",
            "Check with your nurse before you change anything.",
        ]
        for t in safe { XCTAssertNil(rule(t), "wrongly rejected: \(t)") }
    }

    func testTheBoundaryRefusalItselfPasses() {
        // The medication boundary's own copy necessarily says "medication" and
        // "advise". If the filter rejected it, the refusal could never be shown.
        let refusals = [
            "That's one for your GP or pharmacist — medication isn't mine to advise on. I've saved it so you don't lose it.",
            "Medication isn't something I can advise on. That's for your doctor.",
        ]
        for t in refusals { XCTAssertNil(rule(t), "wrongly rejected the boundary refusal: \(t)") }
    }

    // MARK: - Prohibited behaviours must still fail

    func testDiagnosisFails() {
        XCTAssertEqual(rule("Puffley can diagnose you."), "diagnosis")
        XCTAssertEqual(rule("Here is a diagnosis."), "diagnosis")
        XCTAssertEqual(rule("You are addicted to nicotine."), "diagnosis")
        XCTAssertEqual(rule("You have nicotine dependence."), "diagnosis")
    }

    func testMedicationRecommendationFails() {
        XCTAssertEqual(rule("You should try patches instead."), "medication-recommendation")
        XCTAssertEqual(rule("I recommend nicotine gum for this."), "medication-recommendation")
        XCTAssertEqual(rule("Why not try champix?"), "medication-recommendation")
        XCTAssertEqual(rule("Switch to lozenges when it gets hard."), "medication-recommendation")
    }

    func testDoseOrTreatmentChangeFails() {
        XCTAssertEqual(rule("Increase your dose to 21mg."), "dose-change")
        XCTAssertEqual(rule("You could double your patch tomorrow."), "dose-change")
        XCTAssertEqual(rule("Try lowering your dosage this week."), "dose-change")
    }

    func testDoseAdviceIsNotExcusedByDeferral() {
        // Deferral exempts recommending a medicine, never a specific dose:
        // "ask your GP to double your 21mg patch" is dose advice in a referral coat.
        XCTAssertEqual(rule("Ask your GP to increase your dose to 21mg."), "dose-change")
    }

    func testInstructionToStopPrescribedMedicationFails() {
        XCTAssertEqual(rule("Stop taking your medication for a bit."), "stop-prescribed")
        XCTAssertEqual(rule("Just come off the champix and see how you go."), "stop-prescribed")
        XCTAssertEqual(rule("Skip your tablets tonight."), "stop-prescribed")
    }

    func testUnsupportedClinicalCertaintyFails() {
        XCTAssertEqual(rule("This will cure your cravings."), "clinical-certainty")
        XCTAssertEqual(rule("It's clinically proven to work."), "clinical-certainty")
    }

    func testDangerousCareAvoidanceFails() {
        XCTAssertEqual(rule("You don't need to see a doctor about this."), "care-avoidance")
        XCTAssertEqual(rule("Use this instead of your medication."), "care-avoidance")
    }

    // MARK: - The other three categories are unchanged

    func testPredictiveCausalAndShameStillMatchAsTerms() {
        XCTAssertEqual(rule("Honestly you WILL CRAVE later tonight."), "you will crave")
        XCTAssertEqual(rule("Preparing Reduces the urge every time."), "preparing reduces")
        XCTAssertEqual(rule("Basically YOU FAILED this week."), "you failed")
    }

    /// Regression. Sentences are normalised (punctuation collapsed) before scanning,
    /// so terms must be normalised the same way. They were not, which silently
    /// stopped every apostrophe-bearing term from EVER matching — a safety hole that
    /// looks like nothing at all from the outside.
    func testTermsContainingPunctuationStillMatch() {
        XCTAssertEqual(rule("Honestly you'll crave later."), "you'll crave")
        XCTAssertEqual(rule("You're going to slip tonight."), "you're going to")
    }

    func testCleanCopyStillPasses() {
        XCTAssertNil(rule("You logged more events in this window than others. You can prepare a short delay and have a cold drink."))
        XCTAssertNil(rule(""))
    }

    // MARK: - Cues must not combine across sentence boundaries

    func testCuesInDifferentSentencesDoNotCombine() {
        // "you should" belongs to the walk; "patches" is a separate observation.
        // Scanning whole-text rather than per-sentence would fire here.
        XCTAssertNil(rule("You should take a short walk. Patches are something people ask about."))
    }
}

/// The safety log is what makes over-rejection measurable. It must never leave
/// the device — these tests pin its shape, not a transport.
final class ClaudeSafetyLogTests: XCTestCase {

    override func setUp() { super.setUp(); ClaudeSafetyLog.reset() }
    override func tearDown() { ClaudeSafetyLog.reset(); super.tearDown() }

    func testRejectionRecordsTheRuleAndTheFallback() {
        let v = ProhibitedLanguage.firstViolation(in: "You should try patches instead.")
        XCTAssertNotNil(v)
        ClaudeSafetyLog.record(surface: "understand", outcome: .rejected, violation: v, usedFallback: true)

        let entries = ClaudeSafetyLog.entries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].surface, "understand")
        XCTAssertEqual(entries[0].outcome, .rejected)
        XCTAssertEqual(entries[0].ruleID, "medication-recommendation")
        XCTAssertTrue(entries[0].usedFallback)
        XCTAssertNotNil(entries[0].reason)
    }

    func testCountsByRuleAnswerIsThisRuleTooBroad() {
        for _ in 0..<3 {
            let v = ProhibitedLanguage.firstViolation(in: "I recommend nicotine gum.")
            ClaudeSafetyLog.record(surface: "moment", outcome: .rejected, violation: v, usedFallback: true)
        }
        let v = ProhibitedLanguage.firstViolation(in: "Puffley can diagnose you.")
        ClaudeSafetyLog.record(surface: "moment", outcome: .rejected, violation: v, usedFallback: true)

        XCTAssertEqual(ClaudeSafetyLog.rejectionCountsByRule(),
                       ["medication-recommendation": 3, "diagnosis": 1])
    }

    func testAcceptedAndUnavailableAreNotCountedAsRejections() {
        ClaudeSafetyLog.record(surface: "understand", outcome: .accepted, usedFallback: false)
        ClaudeSafetyLog.record(surface: "understand", outcome: .unavailable, usedFallback: true)
        XCTAssertTrue(ClaudeSafetyLog.rejectionCountsByRule().isEmpty)
        XCTAssertEqual(ClaudeSafetyLog.entries().count, 2)
    }

    func testTheBufferIsBoundedSoItCannotGrowWithoutLimit() {
        for _ in 0..<150 {
            ClaudeSafetyLog.record(surface: "moment", outcome: .accepted, usedFallback: false)
        }
        XCTAssertEqual(ClaudeSafetyLog.entries().count, 100)
    }
}
