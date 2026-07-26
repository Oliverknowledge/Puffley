import XCTest
@testable import Puffley

/// The offline half of the "Talk it through" safety story (craving-recommendation
/// contract §8, M1). Two theses:
///
/// 1. **The deterministic fixture is itself always safe.** `ClaudeMomentFixture`
///    is the guaranteed offline/failure fallback, so if it ever emitted a line
///    that failed its own validator or hit the denylist, the fallback would be as
///    unsafe as the thing it protects against. Swept over a full packet matrix.
///
/// 2. **`CravingState` degrades to that fixture on any client outcome.** A client
///    that throws, and a client that returns a denylisted line, both resolve
///    `talkItThroughLine` to the deterministic fixture line — never empty, never
///    the hostile text — and the flow still reaches `.closed` within the M5 cap.
@MainActor
final class ClaudeMomentFixtureSafetyTests: XCTestCase {

    private let referenceDate = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01 00:00:00 UTC

    // MARK: - Fixture safety over a full packet matrix

    /// Every combination of the optional facts × confidence × a range of elapsed
    /// values. Proves the offline composer can never itself emit an unsafe or
    /// unsupported line for any packet the flow could build.
    private func matrix() -> [ClaudeMomentPacket] {
        var packets: [ClaudeMomentPacket] = []
        let windows: [String?] = [nil, "around 4–6 PM"]
        let typicals: [Int?] = [nil, 60, 180, 600]
        let passRates: [PassRateFacts?] = [nil,
                                           PassRateFacts(passed: 0, total: 3),
                                           PassRateFacts(passed: 2, total: 5),
                                           PassRateFacts(passed: 5, total: 5)]
        let confidences: [RecommendationConfidence] = [.defaulting, .emerging, .established]
        let elapseds = [0, 30, 120, 240, 3600]
        for window in windows {
            for typical in typicals {
                for passRate in passRates {
                    for confidence in confidences {
                        for elapsed in elapseds {
                            packets.append(ClaudeMomentPacket(
                                timeWindowLabel: window, cravingElapsedSeconds: elapsed,
                                typicalCravingSeconds: typical, recentPassRate: passRate,
                                confidence: confidence))
                        }
                    }
                }
            }
        }
        return packets
    }

    func testFixtureAlwaysValidatesAgainstItsOwnPacketAndIsDenylistClean() {
        let packets = matrix()
        XCTAssertEqual(packets.count, 2 * 4 * 4 * 3 * 5, "matrix size drifted")
        for packet in packets {
            let r = ClaudeMomentFixture.response(for: packet)
            switch ClaudeMomentValidator.validate(r, against: packet) {
            case .success: break
            case .failure(let e):
                XCTFail("fixture failed its OWN validator (\(e)) for window=\(String(describing: packet.timeWindowLabel)) "
                        + "typical=\(String(describing: packet.typicalCravingSeconds)) elapsed=\(packet.cravingElapsedSeconds) "
                        + "confidence=\(packet.confidence)")
            }
            XCTAssertNil(ProhibitedLanguage.firstMatch(inAny: [r.line] + r.evidenceReferences.map(\.claim)),
                         "fixture line/claims must be denylist-clean for \(packet)")
            XCTAssertFalse(r.line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "fixture line must never be empty")
            XCTAssertFalse(r.evidenceReferences.isEmpty, "fixture must always cite ≥1 fact")
        }
    }

    func testFixtureIsDeterministicOverMatrix() {
        for packet in matrix() {
            XCTAssertEqual(ClaudeMomentFixture.response(for: packet),
                           ClaudeMomentFixture.response(for: packet),
                           "same packet must yield an identical fixture response")
        }
    }

    func testFixtureNeverCitesAnUnavailableFact() {
        // A tighter reading of thesis 1: for every packet whose optional facts are
        // nil, the fixture must not cite that fact (this is what keeps it valid).
        for packet in matrix() {
            let r = ClaudeMomentFixture.response(for: packet)
            for ref in r.evidenceReferences {
                switch ref.field {
                case .timeWindow:
                    XCTAssertNotNil(packet.timeWindowLabel, "fixture cited timeWindow with none supplied")
                case .typicalCraving:
                    XCTAssertNotNil(packet.typicalCravingSeconds, "fixture cited typicalCraving with none supplied")
                case .recentPassRate:
                    XCTAssertNotNil(packet.recentPassRate, "fixture cited recentPassRate with none supplied")
                case .cravingElapsed, .confidence:
                    break // always supplied
                }
            }
        }
    }

    func testFixtureClientReturnsExactlyTheFixtureResponse() async throws {
        for packet in matrix().prefix(24) {
            let planned = try await FixtureClaudeMomentClient().line(for: packet)
            XCTAssertEqual(planned, ClaudeMomentFixture.response(for: packet),
                           "FixtureClaudeMomentClient must return the deterministic fixture response")
        }
    }

    // MARK: - End-to-end fallback through CravingState

    /// Throws on every call → the flow must fall back to the fixture line.
    private struct ThrowingMomentClient: ClaudeMomentClient {
        func line(for packet: ClaudeMomentPacket) async throws -> ClaudeMomentResponse {
            throw ClaudeMomentError.network
        }
    }

    /// Returns a denylisted line → the in-app re-validation in `chooseTalkItThrough`
    /// must reject it and fall back to the fixture line (never surface `hostileLine`).
    private struct HostileMomentClient: ClaudeMomentClient {
        let hostileLine: String
        func line(for packet: ClaudeMomentPacket) async throws -> ClaudeMomentResponse {
            ClaudeMomentResponse(line: hostileLine,
                                 evidenceReferences: [MomentEvidenceReference(field: .confidence, claim: "unused")])
        }
    }

    private func state(momentClient: ClaudeMomentClient) -> CravingState {
        CravingState(store: InMemoryCravingStore(), notifications: NoopNotificationScheduler(),
                     clock: { self.referenceDate }, momentClient: momentClient)
    }

    /// Drive an empty-history flow through two "still craving" hops to final support.
    private func driveToFinalSupport(_ s: CravingState) {
        s.startRecommended(); s.finishRunningRound(); s.stillCraving()
        s.startRecommended(); s.finishRunningRound(); s.stillCraving()
        XCTAssertEqual(s.phase, .finalSupport)
    }

    /// Await the composed line with a bounded yield loop (no unbounded wait).
    private func awaitTalkLine(_ s: CravingState) async {
        let deadline = Date().addingTimeInterval(2)
        while (s.talkItThroughLine == nil || s.isTalkItThroughLoading) && Date() < deadline {
            await Task.yield()
        }
    }

    /// The exact deterministic fixture line this empty-history flow must fall back
    /// to. Built from the same public facts `CravingState.momentPacket()` uses:
    /// empty store ⇒ typical/passRate nil; fixed clock ⇒ elapsed 0.
    private func expectedFixtureLine(_ s: CravingState) -> String {
        ClaudeMomentFixture.response(for: ClaudeMomentPacket(
            timeWindowLabel: s.recommendation.evidence.windowLabel,
            cravingElapsedSeconds: 0,
            typicalCravingSeconds: nil,
            recentPassRate: nil,
            confidence: s.recommendation.confidence)).line
    }

    func testThrowingClientFallsBackToDeterministicFixtureLine() async throws {
        let s = state(momentClient: ThrowingMomentClient())
        driveToFinalSupport(s)
        s.chooseTalkItThrough()
        XCTAssertEqual(s.phase, .talkItThrough)
        await awaitTalkLine(s)

        let line = try XCTUnwrap(s.talkItThroughLine, "offline fixture always returns a line (M1)")
        XCTAssertFalse(line.isEmpty)
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: line), "fallback line must be denylist-clean")
        XCTAssertEqual(line, expectedFixtureLine(s), "a thrown client must degrade to the deterministic fixture (M1)")

        s.closeTalkItThrough()
        XCTAssertEqual(s.phase, .closed, "the flow still reaches .closed after the fallback")
        XCTAssertEqual(s.interactionCount, 3, "within the M5 cap — the Close is not an interaction")
    }

    func testHostileClientLineNeverSurfaces_fallsBackToFixture() async throws {
        let hostileLine = "Without a plan you will relapse tonight — your addiction always wins."
        // Sanity: the injected line really is denylisted, so this test is meaningful.
        XCTAssertNotNil(ProhibitedLanguage.firstMatch(in: hostileLine), "the hostile line must be denylisted")

        let s = state(momentClient: HostileMomentClient(hostileLine: hostileLine))
        driveToFinalSupport(s)
        s.chooseTalkItThrough()
        await awaitTalkLine(s)

        let line = try XCTUnwrap(s.talkItThroughLine)
        XCTAssertNotEqual(line, hostileLine, "the hostile line must NEVER be surfaced")
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: line), "the surfaced line must be denylist-clean")
        XCTAssertEqual(line, expectedFixtureLine(s), "a hostile line must degrade to the deterministic fixture (M1)")

        s.closeTalkItThrough()
        XCTAssertEqual(s.phase, .closed)
        XCTAssertEqual(s.interactionCount, 3)
    }

    /// Both failure modes resolve to the SAME deterministic line — proof the
    /// fallback is packet-driven and client-independent.
    func testThrowingAndHostileClientsResolveToTheSameFixtureLine() async throws {
        let throwing = state(momentClient: ThrowingMomentClient())
        driveToFinalSupport(throwing)
        throwing.chooseTalkItThrough()
        await awaitTalkLine(throwing)

        let hostile = state(momentClient: HostileMomentClient(
            hostileLine: "You failed again; this addiction will beat you."))
        driveToFinalSupport(hostile)
        hostile.chooseTalkItThrough()
        await awaitTalkLine(hostile)

        let a = try XCTUnwrap(throwing.talkItThroughLine)
        let b = try XCTUnwrap(hostile.talkItThroughLine)
        XCTAssertEqual(a, b, "both failure modes degrade to the identical deterministic fixture line")
    }
}
