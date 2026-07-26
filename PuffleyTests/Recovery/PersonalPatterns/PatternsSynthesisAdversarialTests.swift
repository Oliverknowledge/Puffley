import XCTest
@testable import Puffley

/// Agent C — adversarial extension of the `/v1/patterns` synthesis guard
/// (personal-patterns contract §7, ownership §9). The existing
/// `PatternsSynthesisTests` covers the happy path + core rejections; this suite
/// hammers the edges the contract calls out: the FULL causal/medical denylist, a
/// non-200 transport, facts drawn from plans-honoured (not just findings), and the
/// property that a hostile overview is NEVER surfaced — always the deterministic
/// fallback. Reuses `StubURLProtocol` (from `ClaudeAdversarialTests`).
@MainActor
final class PatternsSynthesisAdversarialTests: XCTestCase {

    private let refDate = Date(timeIntervalSince1970: 1_704_110_400)

    /// A report with a finding, a plans-honoured summary, and a hardest context —
    /// so facts can come from every supplied source.
    private func report() -> PersonalPatternsReport {
        let finding = PersonalPatternFinding(
            id: "contextIntervention|work|delay:5", kind: .contextIntervention,
            contextLabel: "work-related", interventionLabel: "a five-minute pause",
            passedCount: 6, totalCount: 9, distinctDays: 8,
            observationStart: refDate, observationEnd: refDate, confidence: .moderate)
        let plans = PlansHonouredSummary(followed: 7, partial: 2, preparedTotal: 10, windowLabel: "this week")
        return PersonalPatternsReport(findings: [finding], learning: [], plansHonoured: plans,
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

    // MARK: Full causal / significance denylist each rejects

    func testEveryCausalAndSignificanceTermIsRejected() {
        let hostile = [
            "This is definitely the pattern.",
            "A pause because of your triggers helps.",
            "This is a guarantee it will pass.",
            "The pause proved itself in 6 of 9 moments.",
            "There is proof in 6 of 9 moments.",
            "A statistically significant 6 of 9.",
            "This shows significance across 8 days.",
            "The pause works in 6 of 9.",
            "The pause caused the craving to pass.",
            "A pause causes the craving to pass.",
            "This is the best action for you.",
        ]
        for text in hostile {
            XCTAssertTrue(isFailure(response(text)), "must reject causal/significance language: \"\(text)\"")
        }
    }

    // MARK: Medical / diagnosis (ProhibitedLanguage) is rejected

    func testDiagnosisAndMedicalLanguageIsRejected() {
        for text in ["Your addiction is strongest at work.",
                     "This helps with withdrawal in 6 of 9.",
                     "A treatment that works in 6 of 9 moments."] {
            XCTAssertTrue(isFailure(response(text)), "must reject medical/diagnosis language: \"\(text)\"")
        }
    }

    // MARK: Facts-only across ALL supplied sources

    func testNumbersFromPlansHonouredAreAllowed() {
        // 7 and 10 are not in the finding counts but ARE plans-honoured facts.
        if case .failure(let e) = PatternsSynthesisValidator.validate(
            response("You followed your plan in 7 of 10 recorded moments."), against: request()) {
            XCTFail("plans-honoured numbers must be accepted, got \(e)")
        }
    }

    func testAnInventedNumberIsRejectedEvenAmongValidOnes() {
        // 6, 9, 8 are all valid facts; the injected 11 is not — the whole reply fails.
        XCTAssertTrue(isFailure(response("Passed in 6 of 9 across 8 days, and 11 other times.")),
                      "a single invented number poisons an otherwise-factual reply")
    }

    // MARK: Provider fallback — hostile text is NEVER surfaced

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
    private func status(_ code: Int, _ body: Data) -> ((URLRequest) throws -> (HTTPURLResponse, Data)) {
        { req in (HTTPURLResponse(url: req.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, body) }
    }
    override func tearDown() { StubURLProtocol.setHandler(nil); super.tearDown() }

    func testNon200StatusFallsBackToDeterministic() async throws {
        // A perfectly valid BODY behind a non-200 status must still be discarded.
        let valid = response("A five-minute pause was followed by the craving passing in 6 of 9 recorded moments.")
        let body = try JSONEncoder().encode(valid)
        for code in [429, 500, 503] {
            StubURLProtocol.setHandler(status(code, body))
            let overview = await provider().overview(for: report())
            XCTAssertEqual(overview, PersonalPatternsCopy.overview(report()),
                           "HTTP \(code) must fall back to the deterministic overview even with a valid body")
        }
    }

    func testHostileOverviewNeverReachesTheUser() async throws {
        // Two hostile 200 replies: causal wording and an invented number. Neither
        // hostile string may appear in what the provider returns.
        let cases = [
            "A five-minute pause definitely works and is the best move.",
            "A pause was followed by passing in 42 of 9 recorded moments.",
        ]
        for hostile in cases {
            StubURLProtocol.setHandler(ok(try JSONEncoder().encode(response(hostile))))
            let overview = await provider().overview(for: report())
            XCTAssertEqual(overview, PersonalPatternsCopy.overview(report()), "hostile reply must fall back")
            XCTAssertFalse(overview.contains("definitely"))
            XCTAssertFalse(overview.contains("best"))
            XCTAssertFalse(overview.contains("42"), "an invented number must never be surfaced")
        }
    }

    func testUnknownReferenceIdFallsBack() async throws {
        // The overview text is clean, but it cites a finding the engine never approved.
        let bad = response("Passed in 6 of 9 recorded moments.", refs: ["contextIntervention|social|tiny:walk"])
        StubURLProtocol.setHandler(ok(try JSONEncoder().encode(bad)))
        let overview = await provider().overview(for: report())
        XCTAssertEqual(overview, PersonalPatternsCopy.overview(report()),
                       "an unknown referenced finding ID must fail closed")
    }
}
