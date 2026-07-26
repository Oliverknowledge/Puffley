#if DEBUG
import Foundation

/// Hand-built Craving Replay fixtures for SwiftUI previews and
/// `ReplayAccessibilityTests` (craving-replay contract §8, ownership §10).
/// DEBUG-only; never shipped.
///
/// The lead-up events mirror the contract's own §5 worked example verbatim
/// (`docs/craving-replay-api-contract.md`), so previews and tests exercise
/// exactly the shape a real `/v1/replay` response takes after validation —
/// never an invented shape. `rich`/`lapse` go through
/// `OnDeviceReplayBuilder.assemble`/`.build`, the same assembler the real
/// providers call, so previews show the actual merge/renumber/sufficiency
/// logic, not a hand-faked screen.
enum ReplayPreviewFixtures {
    static let tinyActions = TinyActionCatalog.defaults

    /// Claude-augmented reconstruction — all three provenance types present
    /// (an app-recorded intervention + outcome, the person's own reported
    /// words, and one cautious Claude interpretation).
    static var rich: CravingReplay {
        let craving = Craving(
            timestamp: Date(),
            delayMinutes: 5,
            startedAt: Date().addingTimeInterval(-600),
            endedAt: Date().addingTimeInterval(-300),
            outcome: .resisted,
            wasPrepared: false,
            usedKind: .delay(minutes: 5),
            triggerCategory: .work,
            triggerSource: .claude)

        let leadUp: [CravingReplayEvent] = [
            CravingReplayEvent(order: 0, source: .userReported, kind: .context,
                               text: "You said you'd just finished work.",
                               confidence: .high, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 1, source: .userReported, kind: .context,
                               text: "You walked past the usual shop.",
                               confidence: .high, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 2, source: .userReported, kind: .thought,
                               text: "You thought, \u{201C}one won\u{2019}t matter\u{201D}.",
                               confidence: .high, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 3, source: .claudeInterpretation, kind: .thought,
                               text: "This may have been a negotiation thought.",
                               confidence: .low, supportingInputIDs: ["userText"]),
        ]

        return OnDeviceReplayBuilder.assemble(
            leadUp: leadUp, for: craving, tinyActions: tinyActions,
            observation: "The craving may have begun building during the transition out of work.",
            earlierPoint: ReplayEarlierPoint(
                label: "As work ends",
                reason: "This was the earliest supported context in the replay."),
            source: .claude, promptVersion: ReplayPromptVersion.current)
    }

    /// Sparse — a craving with no context, no move, no outcome recorded and no
    /// raw text. Below the sufficiency floor (contract §4): the honest empty
    /// state, never a fabricated narrative.
    static var sparse: CravingReplay {
        let craving = Craving(timestamp: Date(), delayMinutes: 5, startedAt: Date())
        return OnDeviceReplayBuilder.build(craving: craving, tinyActions: tinyActions)
    }

    /// A lapse ("I vaped") — deterministic-only (no raw text this time), still
    /// compassionate and useful (P-R5): non-shaming outcome copy, a supported
    /// context, and an earlier point.
    static var lapse: CravingReplay {
        let craving = Craving(
            timestamp: Date(),
            delayMinutes: 5,
            startedAt: Date().addingTimeInterval(-900),
            endedAt: Date().addingTimeInterval(-120),
            outcome: .gaveIn,
            wasPrepared: true,
            usedKind: .hold,
            triggerCategory: .stress,
            triggerSource: .onDevice)
        return OnDeviceReplayBuilder.build(craving: craving, tinyActions: tinyActions)
    }
}
#endif
