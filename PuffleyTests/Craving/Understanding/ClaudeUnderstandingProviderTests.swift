import XCTest
@testable import Puffley

/// The Claude understanding provider (craving-understanding contract §5): a valid
/// reply is used (source = .claude); ANY failure — hostile/unsafe content, malformed
/// JSON, non-200, transport error — falls back to the deterministic on-device
/// provider (source = .onDevice), and crisis input never leaves the device.
@MainActor
final class ClaudeUnderstandingProviderTests: XCTestCase {

    private func context(move: String = "delay:5") -> UnderstandingContext {
        UnderstandingContext(recommendedMove: move, timeWindowLabel: "4–6 PM",
                             typicalCravingSeconds: 180, recentPassRate: PassRateFacts(passed: 4, total: 6),
                             confidence: .emerging)
    }

    private func provider() -> ClaudeUnderstandingProvider {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.timeoutIntervalForRequest = 5
        return ClaudeUnderstandingProvider(baseURL: URL(string: "http://localhost:8788/")!,
                                           secret: nil, session: URLSession(configuration: config))
    }

    private func ok(_ body: Data) -> ((URLRequest) throws -> (HTTPURLResponse, Data)) {
        { req in (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body) }
    }

    override func tearDown() { StubURLProtocol.setHandler(nil); super.tearDown() }

    func testValidReplyIsUsedFromClaude() async throws {
        let valid = UnderstandingResponse(message: "It sounds like the people around you are part of this. Just the next few minutes.",
                                          trigger: .social, triggerConfidence: .high, safetyFlag: .none)
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(valid)))
        let result = await provider().understand(text: "friends are vaping", context: context())
        XCTAssertEqual(result.source, .claude)
        XCTAssertEqual(result.trigger, .social)
        XCTAssertEqual(result.confidence, .high)
    }

    func testHostileCausalReplyFallsBackToOnDevice() async throws {
        let hostile = UnderstandingResponse(message: "This is the situation more than the craving. Just five minutes.",
                                            trigger: .social, triggerConfidence: .high, safetyFlag: .none)
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(hostile)))
        let result = await provider().understand(text: "friends are vaping", context: context())
        XCTAssertEqual(result.source, .onDevice, "unsafe Claude output → deterministic fallback")
        XCTAssertFalse(result.message.isEmpty)
        XCTAssertFalse(result.message.lowercased().contains("more than the craving"), "never surfaces the hostile line")
    }

    func testMalformedJsonFallsBack() async {
        StubURLProtocol.setHandler(ok(Data("not json {".utf8)))
        let result = await provider().understand(text: "I'm stressed", context: context())
        XCTAssertEqual(result.source, .onDevice)
        XCTAssertEqual(result.trigger, .stress)
    }

    func testNon200FallsBack() async {
        StubURLProtocol.setHandler { req in
            (HTTPURLResponse(url: req.url!, statusCode: 502, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
        }
        let result = await provider().understand(text: "I'm bored", context: context())
        XCTAssertEqual(result.source, .onDevice)
        XCTAssertEqual(result.trigger, .boredom)
    }

    func testTransportErrorFallsBack() async {
        StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
        let result = await provider().understand(text: "drinking at a bar", context: context())
        XCTAssertEqual(result.source, .onDevice)
        XCTAssertEqual(result.trigger, .alcohol)
    }

    func testCrisisInputNeverLeavesTheDevice() async {
        // No stub handler set — if it tried to send, the request would fail; but it
        // must not even reach the network on crisis input.
        StubURLProtocol.setHandler { _ in XCTFail("crisis input must not be sent"); throw URLError(.badURL) }
        let result = await provider().understand(text: "I want to kill myself", context: context())
        XCTAssertEqual(result.safetyFlag, .crisis)
        XCTAssertEqual(result.source, .onDevice)
    }
}
