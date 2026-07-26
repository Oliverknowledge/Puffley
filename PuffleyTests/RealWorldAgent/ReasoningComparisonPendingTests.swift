import XCTest
import SwiftUI
@testable import Puffley

/// The rule-vs-Puffley screen's waiting state.
///
/// The live Claude read takes 6–16 seconds. Before this existed the whole screen was
/// held back until it returned, so the demo showed a blank Today screen for that long
/// and it read as a hang. The rule's half needs no network at all, so it is shown at
/// once and the wait becomes the comparison rather than dead air.
///
/// What these tests protect is the honesty of that: the waiting card must never put
/// words in Claude's mouth before Claude has said them.
@MainActor
final class ReasoningComparisonPendingTests: XCTestCase {

    private func context(place: String = "work", priors: Int = 6) -> RiskContext {
        RiskContext(signal: .leftSavedWorkRegion, placeLabel: place, localHour: 17, weekday: 3,
                    priorCravingsInContext: priors, preparation: .prepared,
                    preparedDelayMinutes: 5, recentResisted: 4, recentLapsed: 1,
                    firedAt: Date(), evidenceIDs: [], todayDescriptor: "")
    }

    /// The pending comparison carries the rule's real verdict — the same
    /// `DeterministicAgentFallback` the production agent uses, not a placeholder.
    func testThePendingStateCarriesTheRealRuleVerdict() {
        let ctx = context()
        let pending = AgentReasoningComparisonBuilder.pending(context: ctx, evidenceCount: 6)
        let ruleDirect = DeterministicAgentFallback.propose(ctx)

        XCTAssertEqual(pending.ruleWouldAct, ruleDirect != nil,
                       "the rule half must be the real verdict, available with no network")
        if let ruleDirect {
            XCTAssertEqual(pending.ruleLine, ruleDirect.userFacingReason)
        }
        XCTAssertEqual(pending.placeLabel, "work")
    }

    /// Nothing is attributed to Claude before Claude has answered. An empty read is the
    /// correct value here — the view renders its waiting state instead.
    func testNothingIsPutInClaudesVoiceWhileWaiting() {
        let pending = AgentReasoningComparisonBuilder.pending(context: context(), evidenceCount: 6)

        XCTAssertTrue(pending.claudeRead.isEmpty,
                      "a read that has not happened must not have text")
        XCTAssertNil(pending.claudeAlternative)
        XCTAssertFalse(pending.claudeActed,
                       "Puffley has not acted — it has not finished reading")
        XCTAssertFalse(pending.isSample,
                       "pending is not a sample; a sample is a canned answer, this is no answer yet")
    }

    /// The waiting copy names how many past moments are being weighed — a number the
    /// device already knows — and never a conclusion about them.
    func testTheWaitingCopyStatesTheCountNotAVerdict() {
        XCTAssertEqual(AgentReasoningCompareView.Copy.readingDetail(6),
                       "6 past moments at this place. The rule above looked at none of them.")
        XCTAssertEqual(AgentReasoningCompareView.Copy.readingDetail(1),
                       "1 past moment at this place. The rule above looked at none of them.")
        XCTAssertEqual(AgentReasoningCompareView.Copy.readingDetail(0),
                       "The rule above has already decided. Puffley is still looking.")

        for text in [AgentReasoningCompareView.Copy.reading,
                     AgentReasoningCompareView.Copy.readingDetail(6),
                     AgentReasoningCompareView.Copy.readingDetail(0)] {
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: text))
            for claim in ["risky", "danger", "will crave", "you should"] {
                XCTAssertFalse(text.lowercased().contains(claim),
                               "\"\(text)\" states a conclusion before one has been reached")
            }
        }
    }

    func testBothStatesRender() {
        let pending = AgentReasoningComparisonBuilder.pending(context: context(), evidenceCount: 6)
        XCTAssertNotNil(ImageRenderer(content:
            AgentReasoningCompareView(comparison: pending, isReading: true)
                .frame(width: 390, height: 800)).uiImage,
            "the waiting state must render")

        XCTAssertNotNil(ImageRenderer(content:
            AgentReasoningCompareView(comparison: pending, isReading: false)
                .frame(width: 390, height: 800)).uiImage,
            "the resolved state must render")
    }
}
