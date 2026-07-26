import XCTest
@testable import Puffley

/// The deterministic replay engine (craving-replay contract §4). The engine owns every
/// app-recorded event, all timestamps, sufficiency, and the earlier point. These are
/// truth-tables over structured `Craving` fields — no Claude, no raw text.
final class OnDeviceReplayBuilderTests: XCTestCase {

    private let cal = Calendar(identifier: .gregorian)

    private func craving(trigger: CravingTrigger? = .work, used: InterventionKind? = .delay(minutes: 5),
                         outcome: CravingOutcome? = .resisted) -> Craving {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                       endedAt: outcome == nil ? nil : start.addingTimeInterval(300),
                       outcome: outcome, recommendedKind: used, usedKind: used,
                       triggerCategory: trigger, triggerSource: .claude)
    }

    // MARK: - App-recorded skeleton

    func testFullCravingProducesOrderedProvenancedSkeleton() {
        let replay = OnDeviceReplayBuilder.build(craving: craving(), calendar: cal)
        XCTAssertTrue(replay.isSufficient)
        let kinds = replay.events.map(\.kind)
        XCTAssertEqual(kinds, [.context, .craving, .intervention, .outcome])
        // Every event is app-recorded, high confidence, non-empty provenance.
        for e in replay.events {
            XCTAssertEqual(e.source, .appRecorded)
            XCTAssertEqual(e.confidence, .high)
            XCTAssertFalse(e.supportingInputIDs.isEmpty)
            XCTAssertTrue(Set(e.supportingInputIDs).isSubset(of: Set(ReplayInputID.all)))
        }
        // Order is contiguous from 0.
        XCTAssertEqual(replay.events.map(\.order), Array(0..<replay.events.count))
    }

    func testNoInventedTimestamps() {
        let replay = OnDeviceReplayBuilder.build(craving: craving(), calendar: cal)
        let context = replay.events.first { $0.kind == .context }
        let marker = replay.events.first { $0.kind == .craving }
        let intervention = replay.events.first { $0.kind == .intervention }
        let outcome = replay.events.first { $0.kind == .outcome }
        // Context and the craving-start marker have NO timestamp — start time is unknown.
        XCTAssertNil(context?.timestamp)
        XCTAssertNil(marker?.timestamp)
        // Intervention/outcome carry the real recorded times.
        XCTAssertNotNil(intervention?.timestamp)
        XCTAssertNotNil(outcome?.timestamp)
    }

    func testOutcomeSentenceIsNonShamingOnLapse() {
        let replay = OnDeviceReplayBuilder.build(craving: craving(outcome: .gaveIn), calendar: cal)
        let outcome = replay.events.first { $0.kind == .outcome }
        XCTAssertNotNil(outcome)
        let text = outcome!.text.lowercased()
        XCTAssertFalse(text.contains("failed"))
        XCTAssertFalse(text.contains("relapse"))
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: outcome!.text))
    }

    // MARK: - Sufficiency

    func testBareCravingIsInsufficient() {
        // No trigger, no outcome — only a started pause → 1 substantive event.
        let bare = craving(trigger: nil, used: .delay(minutes: 5), outcome: nil)
        let replay = OnDeviceReplayBuilder.build(craving: bare, calendar: cal)
        XCTAssertFalse(replay.isSufficient)
        XCTAssertTrue(replay.events.isEmpty)
        XCTAssertNil(replay.observation)
        XCTAssertNil(replay.earlierPoint)
    }

    func testContextPlusOutcomeIsSufficient() {
        let c = craving(trigger: .social, used: nil, outcome: .resisted)
        let replay = OnDeviceReplayBuilder.build(craving: c, calendar: cal)
        XCTAssertTrue(replay.isSufficient)   // context + outcome = 2 substantive
    }

    // MARK: - Earlier point & observation

    func testEarlierPointFromContext() {
        let replay = OnDeviceReplayBuilder.build(craving: craving(trigger: .work), calendar: cal)
        XCTAssertEqual(replay.earlierPoint?.reason, ReplayCopy.earlierPointContextReason)
        XCTAssertEqual(replay.earlierPoint?.label, ReplayCopy.earlierPointLabel(for: .work))
    }

    func testEarlierPointFromTimeWhenNoContext() {
        // No context but an outcome makes it sufficient; earlier point falls to time.
        let c = craving(trigger: nil, used: .delay(minutes: 5), outcome: .resisted)
        let replay = OnDeviceReplayBuilder.build(craving: c, calendar: cal)
        XCTAssertEqual(replay.earlierPoint?.label, ReplayCopy.earlierPointTimeLabel)
        XCTAssertTrue(replay.earlierPoint?.reason.contains("earliest recorded signal") ?? false)
    }

    func testDeterministicObservationOnlyWithContext() {
        XCTAssertNotNil(OnDeviceReplayBuilder.build(craving: craving(trigger: .work), calendar: cal).observation)
        let noContext = craving(trigger: nil, used: .delay(minutes: 5), outcome: .resisted)
        XCTAssertNil(OnDeviceReplayBuilder.build(craving: noContext, calendar: cal).observation)
    }

    // MARK: - Assembly with Claude lead-up

    func testAssembleMergesLeadUpBeforeSkeletonAndDedupesContext() {
        let leadUp = [
            CravingReplayEvent(order: 0, source: .userReported, kind: .context,
                               text: "You said you'd finished work.", confidence: .high, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 1, source: .userReported, kind: .thought,
                               text: "You thought, “one won’t matter”.", confidence: .high, supportingInputIDs: ["userText"]),
        ]
        let replay = OnDeviceReplayBuilder.assemble(
            leadUp: leadUp, for: craving(trigger: .work), tinyActions: [],
            observation: "obs", earlierPoint: nil, source: .claude, promptVersion: 1)
        // Lead-up first, then the engine's own context is dropped (Claude supplied one),
        // then craving marker → intervention → outcome.
        XCTAssertEqual(replay.events.map(\.kind), [.context, .thought, .craving, .intervention, .outcome])
        XCTAssertEqual(replay.events.filter { $0.kind == .context }.count, 1)
        XCTAssertEqual(replay.events.map(\.order), Array(0..<replay.events.count))
        XCTAssertEqual(replay.source, .claude)
    }
}
