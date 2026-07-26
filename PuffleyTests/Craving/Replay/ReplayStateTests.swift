import XCTest
@testable import Puffley

/// A provider that returns a fixed reconstruction (no network) so the state's crisis
/// screen, edit/remove affordances, and handoff can be tested deterministically.
private struct StubReplayProvider: ReplayProvider {
    let replay: CravingReplay
    func replay(for input: ReplayInput, now: Date, calendar: Calendar) async -> CravingReplay { replay }
}

@MainActor
final class ReplayStateTests: XCTestCase {

    private func craving() -> Craving {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                       endedAt: start.addingTimeInterval(300), outcome: .resisted,
                       recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5),
                       triggerCategory: .work, triggerSource: .claude)
    }

    private func mixedReplay() -> CravingReplay {
        let events = [
            CravingReplayEvent(order: 0, source: .userReported, kind: .context,
                               text: "You said you'd finished work.", confidence: .high, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 1, source: .claudeInterpretation, kind: .thought,
                               text: "This may have been a negotiation thought.", confidence: .low, supportingInputIDs: ["userText"]),
            CravingReplayEvent(order: 2, source: .appRecorded, kind: .intervention,
                               text: "You started a 5-minute pause.", timestamp: Date(), confidence: .high, supportingInputIDs: ["interventionUsed"]),
        ]
        return CravingReplay(events: events, observation: "obs",
                             earlierPoint: ReplayEarlierPoint(label: "As work ends", reason: "r"),
                             isSufficient: true, source: .claude, promptVersion: 1)
    }

    private func state(rawText: String?, replay: CravingReplay,
                       canPrepare: Bool = false, onPrepare: @escaping () -> Void = {}) -> ReplayState {
        ReplayState(input: ReplayInput(craving: craving(), rawText: rawText),
                    provider: StubReplayProvider(replay: replay),
                    onPrepareEarlier: onPrepare, canPrepareEarlier: { canPrepare })
    }

    func testLoadPublishesReconstruction() async {
        let s = state(rawText: "finished work", replay: mixedReplay())
        s.load()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(s.events.count, 3)
        XCTAssertTrue(s.isSufficient)
        XCTAssertFalse(s.showCrisisResources)
    }

    func testCrisisTextSuppressesReplayBeforeProvider() async {
        // Even though the stub would return a full replay, crisis text short-circuits it.
        let s = state(rawText: "i don't want to be alive", replay: mixedReplay())
        s.load()
        XCTAssertTrue(s.showCrisisResources)
        XCTAssertFalse(s.isSufficient)
        XCTAssertTrue(s.events.isEmpty)
    }

    func testEditOnlyUserReported() async {
        let s = state(rawText: "x", replay: mixedReplay())
        s.load(); await settle()
        let userEvent = s.events.first { $0.source == .userReported }!
        let appEvent = s.events.first { $0.source == .appRecorded }!
        s.editText(userEvent.id, to: "You had just clocked off.")
        s.editText(appEvent.id, to: "TAMPERED")
        XCTAssertEqual(s.events.first { $0.id == userEvent.id }?.text, "You had just clocked off.")
        XCTAssertNotEqual(s.events.first { $0.id == appEvent.id }?.text, "TAMPERED", "app-recorded facts are not editable")
    }

    func testRemoveProtectsAppRecordedAndRenumbers() async {
        let s = state(rawText: "x", replay: mixedReplay())
        s.load(); await settle()
        let appEvent = s.events.first { $0.source == .appRecorded }!
        s.remove(appEvent.id)
        XCTAssertTrue(s.events.contains { $0.id == appEvent.id }, "app-recorded truth cannot be removed")

        let interp = s.events.first { $0.source == .claudeInterpretation }!
        s.markInaccurate(interp.id)
        XCTAssertFalse(s.events.contains { $0.id == interp.id })
        XCTAssertEqual(s.events.map(\.order), Array(0..<s.events.count), "order stays contiguous")
    }

    func testMarkInaccurateOnlyInterpretations() async {
        let s = state(rawText: "x", replay: mixedReplay())
        s.load(); await settle()
        let userEvent = s.events.first { $0.source == .userReported }!
        s.markInaccurate(userEvent.id)
        XCTAssertTrue(s.events.contains { $0.id == userEvent.id }, "markInaccurate is for interpretations only")
    }

    func testPrepareEarlierRoutesToEngineWhenAvailable() async {
        var called = false
        let s = state(rawText: "x", replay: mixedReplay(), canPrepare: true, onPrepare: { called = true })
        s.prepareEarlier()
        XCTAssertTrue(called)
        XCTAssertEqual(s.prepareOutcome, .scheduled)
    }

    func testPrepareEarlierHonestWhenNoWindow() async {
        let s = state(rawText: "x", replay: mixedReplay(), canPrepare: false)
        s.prepareEarlier()
        XCTAssertEqual(s.prepareOutcome, .notYet)
        XCTAssertTrue(s.prepareConfirmationText().contains("suggest"))
    }

    private func settle() async {
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
}
