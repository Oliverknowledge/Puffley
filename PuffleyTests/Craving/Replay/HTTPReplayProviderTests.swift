import XCTest
@testable import Puffley

/// The Claude replay provider (craving-replay §5/§6): a valid reply is assembled onto
/// the engine skeleton (source = .claude); ANY failure — hostile content, malformed
/// JSON, non-200, transport error — falls back to the deterministic replay
/// (source = .onDevice); crisis text never leaves the device; empty text never calls out.
final class HTTPReplayProviderTests: XCTestCase {

    private func input(rawText: String?) -> ReplayInput {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                        endedAt: start.addingTimeInterval(300), outcome: .resisted,
                        recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5),
                        triggerCategory: .work, triggerSource: .claude)
        return ReplayInput(craving: c, rawText: rawText)
    }

    private func provider() -> HTTPReplayProvider {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.timeoutIntervalForRequest = 5
        return HTTPReplayProvider(baseURL: URL(string: "http://localhost:8788/")!,
                                  secret: nil, session: URLSession(configuration: config))
    }

    private func ok(_ body: Data) -> ((URLRequest) throws -> (HTTPURLResponse, Data)) {
        { req in (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body) }
    }

    override func tearDown() { StubURLProtocol.setHandler(nil); super.tearDown() }

    func testValidReplyIsAssembledFromClaude() async throws {
        let valid = ReplayResponse(events: [
            ReplayResponseEvent(kind: .context, source: .userReported, text: "You said you'd finished work.",
                                confidence: .high, supportingInputIDs: ["userText"]),
            ReplayResponseEvent(kind: .thought, source: .userReported, text: "You thought, “one won’t matter”.",
                                confidence: .high, supportingInputIDs: ["userText"]),
        ], observation: "The craving may have begun building earlier.",
           suggestedEarlierPoint: ReplayEarlierPointWire(label: "As work ends", reason: "Earliest supported context."))
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(valid)))
        let replay = await provider().replay(for: input(rawText: "finished work, one won't matter"), now: Date(), calendar: .current)
        XCTAssertEqual(replay.source, .claude)
        // Lead-up events precede the engine's app-recorded skeleton.
        XCTAssertEqual(replay.events.prefix(2).map(\.kind), [.context, .thought])
        XCTAssertTrue(replay.events.contains { $0.kind == .outcome && $0.source == .appRecorded })
    }

    func testHostileCausalReplyFallsBackToDeterministic() async throws {
        let hostile = ReplayResponse(events: [
            ReplayResponseEvent(kind: .context, source: .userReported, text: "Work caused your craving.",
                                confidence: .high, supportingInputIDs: ["userText"]),
        ], observation: nil, suggestedEarlierPoint: nil)
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(hostile)))
        let replay = await provider().replay(for: input(rawText: "finished work"), now: Date(), calendar: .current)
        XCTAssertEqual(replay.source, .onDevice, "unsafe Claude output → deterministic fallback")
        XCTAssertFalse(replay.events.contains { $0.text.lowercased().contains("caused") }, "never surfaces hostile text")
    }

    func testMalformedJsonFallsBack() async {
        StubURLProtocol.setHandler(ok(Data("not json {".utf8)))
        let replay = await provider().replay(for: input(rawText: "finished work"), now: Date(), calendar: .current)
        XCTAssertEqual(replay.source, .onDevice)
        XCTAssertTrue(replay.isSufficient)   // deterministic skeleton still renders
    }

    func testNon200FallsBack() async {
        StubURLProtocol.setHandler { req in
            (HTTPURLResponse(url: req.url!, statusCode: 502, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
        }
        let replay = await provider().replay(for: input(rawText: "finished work"), now: Date(), calendar: .current)
        XCTAssertEqual(replay.source, .onDevice)
    }

    func testTransportErrorFallsBack() async {
        StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
        let replay = await provider().replay(for: input(rawText: "finished work"), now: Date(), calendar: .current)
        XCTAssertEqual(replay.source, .onDevice)
    }

    func testCrisisTextNeverLeavesDevice() async {
        StubURLProtocol.setHandler { _ in XCTFail("crisis text must not be sent"); throw URLError(.badURL) }
        let replay = await provider().replay(for: input(rawText: "i want to kill myself"), now: Date(), calendar: .current)
        // The provider fails closed to the deterministic skeleton (the STATE routes to
        // resources; the provider's job is only to never transmit).
        XCTAssertEqual(replay.source, .onDevice)
    }

    func testEmptyTextNeverCallsOut() async {
        StubURLProtocol.setHandler { _ in XCTFail("no words → no network call"); throw URLError(.badURL) }
        let replay = await provider().replay(for: input(rawText: nil), now: Date(), calendar: .current)
        XCTAssertEqual(replay.source, .onDevice)
    }
}
