import XCTest
@testable import Puffley

/// The Engine-owned trigger→move policy (craving-understanding contract §5):
/// deterministic, high-confidence-only, sanctioned-moves-only, and total (base
/// unchanged for every unrefined case). Claude never changes the move directly —
/// the ENGINE applies this from a high-confidence trigger.
final class TriggerPolicyTests: XCTestCase {

    private let tinyActions = TinyActionCatalog.defaults   // first == water
    private func base(_ kind: InterventionKind = .delay(minutes: 5),
                      _ conf: RecommendationConfidence = .emerging) -> InterventionRecommendation {
        InterventionRecommendation(kind: kind, confidence: conf,
                                   evidence: RecommendationEvidence(windowLabel: "4–6 PM", usedCount: 8, passedCount: 6))
    }

    private func policy(_ trigger: CravingTrigger, _ conf: TriggerConfidence,
                        base: InterventionRecommendation? = nil,
                        tiny: [TinyAction]? = nil) -> InterventionRecommendation {
        RecoveryEngine.applyTriggerPolicy(base: base ?? self.base(), trigger: trigger,
                                          triggerConfidence: conf, tinyActions: tiny ?? tinyActions)
    }

    func testMediumAndLowNeverRefineTheMove() {
        for conf in [TriggerConfidence.medium, .low] {
            for trigger in CravingTrigger.allCases {
                XCTAssertEqual(policy(trigger, conf), base(), "\(trigger)/\(conf) must not refine")
            }
        }
    }

    func testHighSocialAlcoholBoredomRefineToATinyAction() {
        for trigger in [CravingTrigger.social, .alcohol, .boredom] {
            let r = policy(trigger, .high)
            XCTAssertEqual(r.kind, .tinyAction(id: "water"), "\(trigger) → first tiny action")
            XCTAssertEqual(r.confidence, .defaulting, "words-driven nudge stays generic, never overclaims")
        }
    }

    func testHighOtherTriggersLeaveTheBaseUnchanged() {
        for trigger in [CravingTrigger.stress, .emotional, .celebration, .work, .habit, .unknown] {
            XCTAssertEqual(policy(trigger, .high), base(), "\(trigger) keeps the base move")
        }
    }

    func testHighSocialWithNoTinyActionsFallsBackToBase() {
        let r = policy(.social, .high, tiny: [])
        XCTAssertEqual(r, base(), "no sanctioned tiny action available → base unchanged")
    }

    func testOnlySanctionedMovesAreEverProduced() {
        // Across the whole matrix, the policy never yields a kind outside {base, hold,
        // delay, a real tiny action} — it never invents a move.
        for trigger in CravingTrigger.allCases {
            for conf in [TriggerConfidence.low, .medium, .high] {
                let r = policy(trigger, conf)
                switch r.kind {
                case .delay, .hold: break
                case .tinyAction(let id): XCTAssertTrue(tinyActions.contains { $0.id == id })
                }
            }
        }
    }
}
