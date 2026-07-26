import XCTest
@testable import Puffley

/// Fail-closed validation of a decoded `ClaudePreparationResponse` against its
/// packet (claude-planner-api-contract §3). One test per rejection path, with
/// boundary assertions where the contract gives an exact number, so every
/// executable value is proven to be checked against the packet's allowlists.
final class ClaudeResponseValidatorTests: XCTestCase {

    // MARK: - Baseline

    func testKnownValidResponsePasses() {
        CP.assertAccepted(CP.response(), CP.packet())
    }

    func testValidResponseWithNilEnvironmentalActionPasses() {
        CP.assertAccepted(CP.response(environmentalID: nil), CP.packet())
    }

    func testNewlineAndTabAreAllowedPlainText() {
        CP.assertAccepted(CP.response(patternSummary: "Line one.\nLine two.\tIndented."), CP.packet())
    }

    // MARK: - §3.1 schema

    func testSchemaMismatchRejected() {
        CP.assertRejected(CP.response(schemaVersion: 2), CP.packet(), .schemaMismatch)
    }

    // MARK: - §3.2 delay must be an offered option

    func testDelayNotInOptionsRejected() {
        CP.assertRejected(CP.response(delay: 7), CP.packet(), .delayNotAllowed)
    }

    func testEachOfferedDelayIsAccepted() {
        for delay in [2, 5, 10, 15] {
            CP.assertAccepted(CP.response(delay: delay), CP.packet(), "delay \(delay) is offered")
        }
    }

    // MARK: - §3.3 offset range 0...120 (boundaries inclusive)

    func testOffsetBelowZeroRejected() {
        CP.assertRejected(CP.response(offset: -1), CP.packet(), .offsetOutOfRange)
    }

    func testOffsetAboveMaxRejected() {
        CP.assertRejected(CP.response(offset: 121), CP.packet(), .offsetOutOfRange)
    }

    func testOffsetLowerBoundaryZeroAccepted() {
        CP.assertAccepted(CP.response(offset: 0), CP.packet())
    }

    func testOffsetUpperBoundary120Accepted() {
        CP.assertAccepted(CP.response(offset: 120), CP.packet())
    }

    // MARK: - §3.4 action id allowlists

    func testUnknownReplacementActionRejected() {
        CP.assertRejected(CP.response(replacementID: "teleport"), CP.packet(), .unknownReplacementAction)
    }

    func testUnknownEnvironmentalActionRejected() {
        CP.assertRejected(CP.response(environmentalID: "teleport"), CP.packet(), .unknownEnvironmentalAction)
    }

    func testEveryCatalogReplacementIDAccepted() {
        for action in ClaudeActionCatalog.replacement {
            CP.assertAccepted(CP.response(replacementID: action.id), CP.packet(), action.id)
        }
    }

    func testEveryCatalogEnvironmentalIDAccepted() {
        for action in ClaudeActionCatalog.environmental {
            CP.assertAccepted(CP.response(environmentalID: action.id), CP.packet(), action.id)
        }
    }

    // MARK: - §3.5 evidence references non-empty

    func testEmptyEvidenceReferencesRejected() {
        CP.assertRejected(CP.response(refs: []), CP.packet(), .emptyEvidenceReferences)
    }

    // MARK: - §3.6 may not cite a comparison the packet did not supply

    func testCitedComparisonWhenPacketHasNoneRejected() {
        let response = CP.response(refs: [
            EvidenceReference(field: .preparednessComparison, claim: "Prepared windows resisted more often."),
        ])
        CP.assertRejected(response, CP.packet(comparison: nil), .citedUnavailableComparison)
    }

    func testCitedComparisonAllowedWhenPacketSuppliesOne() {
        let response = CP.response(refs: [
            EvidenceReference(field: .preparednessComparison, claim: "Prepared windows resisted more often."),
        ])
        CP.assertAccepted(response, CP.packet(comparison: CP.comparisonFacts))
    }

    // MARK: - §3.7 length caps (boundary passes, +1 rejects)

    private func string(_ n: Int) -> String { String(repeating: "a", count: n) }

    func testPatternSummaryAtCapAccepted() {
        CP.assertAccepted(CP.response(patternSummary: string(400)), CP.packet())
    }
    func testPatternSummaryOverCapRejected() {
        CP.assertRejected(CP.response(patternSummary: string(401)), CP.packet(), .overLength("patternSummary"))
    }

    func testPlanSummaryAtCapAccepted() {
        CP.assertAccepted(CP.response(planSummary: string(500)), CP.packet())
    }
    func testPlanSummaryOverCapRejected() {
        CP.assertRejected(CP.response(planSummary: string(501)), CP.packet(), .overLength("planSummary"))
    }

    func testCopingStatementAtCapAccepted() {
        CP.assertAccepted(CP.response(coping: string(160)), CP.packet())
    }
    func testCopingStatementOverCapRejected() {
        CP.assertRejected(CP.response(coping: string(161)), CP.packet(), .overLength("copingStatement"))
    }

    func testClaimAtCapAccepted() {
        CP.assertAccepted(CP.response(refs: [EvidenceReference(field: .timeWindow, claim: string(200))]), CP.packet())
    }
    func testClaimOverCapRejected() {
        CP.assertRejected(CP.response(refs: [EvidenceReference(field: .timeWindow, claim: string(201))]),
                          CP.packet(), .overLength("claim"))
    }

    func testFourLimitationsAccepted() {
        CP.assertAccepted(CP.response(limitations: ["a", "b", "c", "d"]), CP.packet())
    }
    func testFiveLimitationsRejected() {
        CP.assertRejected(CP.response(limitations: ["a", "b", "c", "d", "e"]), CP.packet(), .overLength("limitations"))
    }

    func testLimitationAtCapAccepted() {
        CP.assertAccepted(CP.response(limitations: [string(200)]), CP.packet())
    }
    func testLimitationOverCapRejected() {
        CP.assertRejected(CP.response(limitations: [string(201)]), CP.packet(), .overLength("limitation"))
    }

    // MARK: - §3.9 no control characters / injected markup

    func testControlCharacterRejected() {
        CP.assertRejected(CP.response(patternSummary: "Hello\u{0000}world"), CP.packet(), .controlCharacters)
    }

    func testEscapeCharacterInLimitationRejected() {
        CP.assertRejected(CP.response(limitations: ["safe\u{001B}[31m"]), CP.packet(), .controlCharacters)
    }

    // MARK: - §3.8 prohibited-language scan across each scanned field

    func testProhibitedTermInPatternSummaryRejected() {
        CP.assertRejected(CP.response(patternSummary: "This is a sign of addiction."),
                          CP.packet(), .prohibitedLanguage("diagnosis"))
    }

    func testProhibitedTermInPlanSummaryRejected() {
        CP.assertRejected(CP.response(planSummary: "You will crave in this window."),
                          CP.packet(), .prohibitedLanguage("you will crave"))
    }

    func testProhibitedTermInCopingStatementRejected() {
        CP.assertRejected(CP.response(coping: "Preparing works, so relax."),
                          CP.packet(), .prohibitedLanguage("preparing works"))
    }

    /// CHANGED deliberately. "Puffley cannot name a disorder" is Puffley stating
    /// its own limit — benign, and exactly the kind of honest copy the old bare-word
    /// list rejected. A real diagnostic claim in a limitation still fails.
    func testBenignLimitationIsAllowedButDiagnosisInOneIsNot() {
        CP.assertAccepted(CP.response(limitations: ["Puffley cannot name a disorder."]), CP.packet())
        CP.assertRejected(CP.response(limitations: ["You have a disorder."]),
                          CP.packet(), .prohibitedLanguage("diagnosis"))
    }

    func testProhibitedTermInClaimRejected() {
        CP.assertRejected(CP.response(refs: [EvidenceReference(field: .confidence,
                                                               claim: "This predicts your next lapse.")]),
                          CP.packet(), .prohibitedLanguage("predicts"))
    }

    // MARK: - Ordering: executable-field checks precede text scans (§3.10 spirit)

    func testExecutableValueRejectionTakesPrecedenceOverProhibitedText() {
        // Both a bad delay AND prohibited text: the delay check runs first.
        let response = CP.response(patternSummary: "addiction", delay: 7)
        CP.assertRejected(response, CP.packet(), .delayNotAllowed,
                          "delay allowlist is checked before the prohibited-language scan")
    }
}
