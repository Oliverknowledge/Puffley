import XCTest
@testable import Puffley

/// Adversarial + edge coverage for Craving Replay (craving-replay §6/§9/§10, Agent C
/// lane): timezone/calendar edges, unsupported inference, hostile output beyond the
/// core set, assembly determinism, and edit/remove edge cases.
final class ReplayAdversarialTests: XCTestCase {

    private func request() -> ReplayRequest {
        ReplayRequest(userText: "words", contextLabel: "work", timeLabel: "around 5 PM",
                      interventionLabel: "a 5-minute pause", outcomeLabel: "the craving passed",
                      wasPrepared: false)
    }
    private func ev(_ text: String, kind: ReplayEventKind = .context,
                    source: ReplayEventSource = .userReported, ids: [String] = ["userText"]) -> ReplayResponseEvent {
        ReplayResponseEvent(kind: kind, source: source, text: text, confidence: .high, supportingInputIDs: ids)
    }
    private func rejects(_ r: ReplayResponse) -> Bool {
        if case .failure = ReplayValidator.validate(r, against: request()) { return true }
        return false
    }

    // MARK: - Timezone / calendar edges

    func testTimeLabelAcrossBoundaries() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        func label(hour: Int) -> String {
            let d = cal.date(from: DateComponents(year: 2026, month: 7, day: 23, hour: hour, minute: 0))!
            return ReplayCopy.timeLabel(for: d, calendar: cal)
        }
        XCTAssertEqual(label(hour: 0), "around 12 AM")
        XCTAssertEqual(label(hour: 12), "around 12 PM")
        XCTAssertEqual(label(hour: 23), "around 11 PM")
        XCTAssertEqual(label(hour: 13), "around 1 PM")
    }

    func testEarlierPointTimeUsesSuppliedCalendar() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let start = cal.date(from: DateComponents(year: 2026, month: 7, day: 23, hour: 9, minute: 0))!
        let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                        endedAt: start.addingTimeInterval(300), outcome: .resisted,
                        usedKind: .delay(minutes: 5))   // no trigger → time-based earlier point
        let replay = OnDeviceReplayBuilder.build(craving: c, calendar: cal)
        XCTAssertTrue(replay.earlierPoint?.reason.contains("9 AM") ?? false, "uses the supplied calendar's local hour")
    }

    // MARK: - Unsupported inference

    func testRejectsInterpretationCitingUnavailableFact() {
        // A "reading" that leans on a fact Claude was never given (only userText allowed).
        XCTAssertTrue(rejects(ReplayResponse(events: [ev("You paused for a while.", source: .claudeInterpretation, ids: ["delay"])],
                                             observation: nil, suggestedEarlierPoint: nil)))
    }

    func testRejectsEngineOwnedOutcomeSmuggledAsContext() {
        // Correct kind/source/provenance, but the CONTENT asserts the outcome Claude
        // must not author — caught by the causal/denylist net if it implies cause…
        XCTAssertTrue(rejects(ReplayResponse(events: [ev("The craving started when you got home.")],
                                             observation: nil, suggestedEarlierPoint: nil)))
    }

    func testRejectsMixedValidAndInvalidEvent() {
        let r = ReplayResponse(events: [ev("You finished work."), ev("because you were stressed", source: .claudeInterpretation)],
                               observation: nil, suggestedEarlierPoint: nil)
        XCTAssertTrue(rejects(r), "one bad event rejects the whole response (fail closed)")
    }

    // MARK: - Hostile output beyond the core set

    func testRejectsDenylistSynonyms() {
        for bad in ["You will relapse if you keep this up.", "Your withdrawal peaks tonight.",
                    "You have an addiction.", "You should be ashamed."] {
            XCTAssertTrue(rejects(ReplayResponse(events: [ev(bad)], observation: nil, suggestedEarlierPoint: nil)), bad)
        }
    }

    func testNewlinesAndTabsAllowedButOtherControlRejected() {
        // \n and \t are permitted (they're not smuggling); bell/NUL are not.
        XCTAssertFalse(rejects(ReplayResponse(events: [ev("You finished work.\n\tThen walked home.")],
                                              observation: nil, suggestedEarlierPoint: nil)))
        XCTAssertTrue(rejects(ReplayResponse(events: [ev("bell\u{07}here")], observation: nil, suggestedEarlierPoint: nil)))
    }

    // MARK: - Assembly determinism & edit/remove edges

    func testAssemblyIsDeterministic() {
        let c = Craving(timestamp: Date(timeIntervalSince1970: 1_700_000_000), delayMinutes: 5,
                        startedAt: Date(timeIntervalSince1970: 1_700_000_000),
                        endedAt: Date(timeIntervalSince1970: 1_700_000_300), outcome: .resisted,
                        usedKind: .delay(minutes: 5), triggerCategory: .work, triggerSource: .claude)
        let a = OnDeviceReplayBuilder.build(craving: c)
        let b = OnDeviceReplayBuilder.build(craving: c)
        XCTAssertEqual(a.events.map(\.text), b.events.map(\.text))
        XCTAssertEqual(a.events.map(\.kind), b.events.map(\.kind))
    }

    @MainActor
    func testRemovingAllInterpretationsLeavesFactsIntact() async {
        let events = [
            CravingReplayEvent(order: 0, source: .claudeInterpretation, kind: .thought, text: "A reading.", confidence: .low, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 1, source: .userReported, kind: .context, text: "You finished work.", confidence: .high, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 2, source: .appRecorded, kind: .outcome, text: "The craving passed.", timestamp: Date(), confidence: .high, supportingInputIDs: ["outcome"]),
        ]
        let replay = CravingReplay(events: events, observation: nil, earlierPoint: nil,
                                   isSufficient: true, source: .claude, promptVersion: 1)
        let state = ReplayState.preview(replay)
        let interp = state.events.first { $0.source == .claudeInterpretation }!
        state.markInaccurate(interp.id)
        XCTAssertFalse(state.events.contains { $0.source == .claudeInterpretation })
        XCTAssertTrue(state.events.contains { $0.source == .appRecorded }, "facts survive")
        XCTAssertEqual(state.events.map(\.order), Array(0..<state.events.count))
    }
}
