import XCTest
@testable import Puffley

/// Agent B — VoiceOver/provenance contract for the Craving Replay timeline
/// (craving-replay contract §8, ownership §10). `ReplayEventRow` renders each
/// event's fact/interpretation content as ONE combined VoiceOver element whose
/// label is, verbatim:
///
///     "\(provenanceTag). \(text)"  [+ " \(time)." when a timestamp is known]
///
/// with the quiet edit/remove "More options" menu kept as a SEPARATE focusable
/// control (never folded into that label) — mirroring
/// `PersonalPatternsAccessibilityTests`' approach for `PatternFindingCard`.
///
/// SwiftUI's accessibility tree isn't reachable via `UIHostingController` in a
/// headless XCTest host, so — same as the Personal Patterns precedent — this
/// pins the exact label the row composes from `ReplayCopy`/`ReplayState`,
/// which is what VoiceOver actually speaks. It is deterministic, `@MainActor`,
/// no network, no simulator UI automation.
@MainActor
final class ReplayAccessibilityTests: XCTestCase {

    /// The exact combined VoiceOver label `ReplayEventRow` builds (kept in sync
    /// with the view's `voiceOverLabel`).
    private func spokenLabel(_ event: CravingReplayEvent) -> String {
        var label = "\(ReplayCopy.provenanceTag(for: event.source)). \(event.text)"
        if let timestamp = event.timestamp {
            label += " \(timestamp.formatted(date: .omitted, time: .shortened))."
        }
        return label
    }

    // MARK: Provenance tags are distinct across all three sources (P-R4)

    func testProvenanceTagsDifferAcrossAllThreeSources() {
        let tags = ReplayEventSource.allCases.map { ReplayCopy.provenanceTag(for: $0) }
        XCTAssertEqual(Set(tags).count, ReplayEventSource.allCases.count,
                       "every source must have a distinct, spoken-aloud provenance tag: \(tags)")
        XCTAssertEqual(ReplayCopy.provenanceTag(for: .appRecorded), "Recorded by Puffley")
        XCTAssertEqual(ReplayCopy.provenanceTag(for: .userReported), "You said")
        XCTAssertEqual(ReplayCopy.provenanceTag(for: .claudeInterpretation), "Puffley's read")
    }

    // MARK: The empty-state copy is honest and non-empty (P-R7, §8 step 4)

    func testInsufficientStateStringsAreNonEmpty() {
        XCTAssertFalse(ReplayCopy.insufficientLine.isEmpty)
        XCTAssertFalse(ReplayCopy.insufficientDetail.isEmpty)
    }

    func testSparseReplayNeverFabricatesEvents() {
        let replay = ReplayPreviewFixtures.sparse
        XCTAssertFalse(replay.isSufficient)
        XCTAssertTrue(replay.events.isEmpty)
        XCTAssertNil(replay.observation)
        XCTAssertNil(replay.earlierPoint)
    }

    // MARK: A mixed reconstruction, rendered through `ReplayState.preview`, exposes
    // distinct, individually addressable events (§3, §8)

    func testMixedReconstructionExposesDistinctEvents() {
        let state = ReplayState.preview(ReplayPreviewFixtures.rich)

        XCTAssertTrue(state.isSufficient)
        let sources = Set(state.events.map(\.source))
        XCTAssertEqual(sources, [.appRecorded, .userReported, .claudeInterpretation],
                       "the rich preview must exercise all three provenance types")

        // Every event's spoken label is distinct — no two rows would read
        // identically to VoiceOver, even where the underlying text overlaps.
        let labels = state.events.map(spokenLabel)
        XCTAssertEqual(Set(labels).count, labels.count,
                       "every event must have a distinct spoken label: \(labels)")

        for event in state.events {
            XCTAssertFalse(event.text.isEmpty)
            XCTAssertFalse(ReplayCopy.provenanceTag(for: event.source).isEmpty)
        }
    }

    // MARK: An interpretation never carries a timestamp — reinforced at the UI layer
    // it must never look as authoritative as a timestamped fact (P-R3, §8)

    func testClaudeInterpretationEventsCarryNoTimestamp() {
        let state = ReplayState.preview(ReplayPreviewFixtures.rich)
        let interpretations = state.events.filter { $0.source == .claudeInterpretation }
        XCTAssertFalse(interpretations.isEmpty, "fixture must exercise at least one interpretation")
        for event in interpretations {
            XCTAssertNil(event.timestamp)
        }
    }

    // MARK: Edit/remove affordances respect provenance — app-recorded truth is protected,
    // only the person's own words are free-text editable (§8 step 6)

    func testEditAndRemovePermissionsRespectProvenance() {
        let state = ReplayState.preview(ReplayPreviewFixtures.rich)
        XCTAssertFalse(state.events.isEmpty)
        for event in state.events {
            switch event.source {
            case .appRecorded:
                XCTAssertFalse(state.canEdit(event), "app-recorded truth is never free-text editable")
                XCTAssertFalse(state.canRemove(event), "app-recorded truth can never be removed")
            case .userReported:
                XCTAssertTrue(state.canEdit(event))
                XCTAssertTrue(state.canRemove(event))
            case .claudeInterpretation:
                XCTAssertFalse(state.canEdit(event), "an interpretation is marked inaccurate, not rewritten")
                XCTAssertTrue(state.canRemove(event))
            }
        }
    }

    // MARK: A lapse ("I vaped") replay stays useful and non-shaming (P-R5)

    func testLapseReplayIsSufficientAndNonShaming() {
        let replay = ReplayPreviewFixtures.lapse
        XCTAssertTrue(replay.isSufficient)
        XCTAssertFalse(replay.events.isEmpty)
        let banned = ["fail", "failure", "weak", "should have", "you should"]
        for event in replay.events {
            let lower = event.text.lowercased()
            for term in banned {
                XCTAssertFalse(lower.contains(term), "lapse copy leaked shaming term '\(term)': \(lower)")
            }
        }
    }
}
