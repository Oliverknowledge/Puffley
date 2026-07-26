import XCTest
@testable import Puffley

/// The personal-patterns synthesis validator + Claude provider (personal-patterns
/// §7): a valid overview is used; ANY failure (causal/evaluative language, an
/// invented number, over-length, bad refs, malformed/non-200/transport) falls back
/// to the deterministic `PersonalPatternsCopy.overview`.
@MainActor
final class PatternsSynthesisTests: XCTestCase {

    private let refDate = Date(timeIntervalSince1970: 1_704_110_400)

    private func report() -> PersonalPatternsReport {
        let f = PersonalPatternFinding(
            id: "contextIntervention|work|delay:5", kind: .contextIntervention,
            contextLabel: "work-related", interventionLabel: "a five-minute pause",
            passedCount: 6, totalCount: 9, distinctDays: 8,
            observationStart: refDate, observationEnd: refDate, confidence: .moderate)
        return PersonalPatternsReport(findings: [f], learning: [], plansHonoured: nil,
                                      observationStart: refDate, observationEnd: refDate,
                                      distinctDays: 8, lastUpdated: refDate)
    }
    private func request() -> PatternsSynthesisRequest { PatternsSynthesisRequest(report: report()) }
    private func response(_ overview: String, refs: [String] = ["contextIntervention|work|delay:5"]) -> PatternsSynthesisResponse {
        PatternsSynthesisResponse(overview: overview, referencedFindingIDs: refs)
    }
    private func isFailure(_ r: PatternsSynthesisResponse) -> Bool {
        if case .failure = PatternsSynthesisValidator.validate(r, against: request()) { return true }
        return false
    }

    // MARK: validator

    func testValidObservationalOverviewPasses() {
        let r = response("A five-minute pause was followed by the craving passing in 6 of 9 recorded moments across 8 days.")
        if case .failure(let e) = PatternsSynthesisValidator.validate(r, against: request()) { XCTFail("rejected: \(e)") }
    }
    func testCausalAndEvaluativeFail() {
        XCTAssertTrue(isFailure(response("A five-minute pause works for work cravings.")))
        XCTAssertTrue(isFailure(response("A five-minute pause is the best move for you.")))
        XCTAssertTrue(isFailure(response("The pause caused the craving to pass.")))
    }
    func testInventedNumberFails() {
        XCTAssertTrue(isFailure(response("A pause was followed by passing in 7 of 9 moments.")), "7 was not supplied")
    }
    func testSuppliedNumbersPass() {
        if case .failure = PatternsSynthesisValidator.validate(response("Passed in 6 of 9 across 8 days."), against: request()) {
            XCTFail("supplied numbers should pass")
        }
    }
    func testOverLengthEmptyRefsUnknownIdControlCharsFail() {
        XCTAssertTrue(isFailure(response(String(repeating: "a", count: 321))))
        XCTAssertTrue(isFailure(response("Passed in 6 of 9.", refs: [])))
        XCTAssertTrue(isFailure(response("Passed in 6 of 9.", refs: ["nope"])))
        XCTAssertTrue(isFailure(response("Passed in 6 of 9.\u{0007}")))
    }

    // MARK: provider fallback

    private func provider() -> HTTPPatternsSynthesisProvider {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.timeoutIntervalForRequest = 5
        return HTTPPatternsSynthesisProvider(baseURL: URL(string: "http://localhost:8788/")!,
                                             secret: nil, session: URLSession(configuration: config))
    }
    private func ok(_ body: Data) -> ((URLRequest) throws -> (HTTPURLResponse, Data)) {
        { req in (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body) }
    }
    override func tearDown() { StubURLProtocol.setHandler(nil); super.tearDown() }

    func testValidReplyIsUsed() async throws {
        let valid = response("A five-minute pause was followed by the craving passing in 6 of 9 recorded moments.")
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(valid)))
        let overview = await provider().overview(for: report())
        XCTAssertTrue(overview.contains("6 of 9"))
    }
    func testHostileReplyFallsBackToDeterministic() async throws {
        let hostile = response("A five-minute pause works and is the best for you.")
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(hostile)))
        let overview = await provider().overview(for: report())
        let deterministic = PersonalPatternsCopy.overview(report())
        XCTAssertEqual(overview, deterministic, "unsafe overview → deterministic fallback")
        XCTAssertFalse(overview.lowercased().contains("works"))
        XCTAssertFalse(overview.lowercased().contains("best"))
    }
    func testMalformedAndTransportFallBack() async {
        StubURLProtocol.setHandler(ok(Data("not json {".utf8)))
        let a = await provider().overview(for: report())
        XCTAssertEqual(a, PersonalPatternsCopy.overview(report()))
        StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
        let b = await provider().overview(for: report())
        XCTAssertEqual(b, PersonalPatternsCopy.overview(report()))
    }
    func testEmptyReportUsesDeterministicWithoutSending() async {
        StubURLProtocol.setHandler { _ in XCTFail("empty report must not send"); throw URLError(.badURL) }
        let overview = await provider().overview(for: .empty)
        XCTAssertEqual(overview, PersonalPatternsCopy.overview(.empty))
    }
}
