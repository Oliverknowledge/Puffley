import XCTest
@testable import Puffley

/// Unit coverage for `PuffLoggingService` (contract §3, §5): the ONE place a
/// puff is appended. Asserts the exact `PuffEntry` written for each entry point
/// (`+1` exact, `+5` estimate, retroactive), that the active session id is
/// stamped when one is open and `nil` otherwise, and that deliberate rapid
/// repeats every count (no dedup swallowing).
final class PuffLoggingServiceTests: XCTestCase {

    private let fixedNow = Date(timeIntervalSince1970: 1_700_000_000) // deterministic clock

    private func makeService(puffStore: PuffStore = InMemoryPuffStore(),
                             sessionStore: VapeSessionStore = InMemoryVapeSessionStore(),
                             now: Date? = nil) -> PuffLoggingService {
        let clockDate = now ?? fixedNow
        return PuffLoggingService(puffStore: puffStore, sessionStore: sessionStore,
                                  clock: { clockDate })
    }

    // MARK: logSingle — exact, stamped

    func testLogSingleAppendsOneExactEntryAtTheClockTime() throws {
        let store = InMemoryPuffStore()
        let service = makeService(puffStore: store)

        _ = try service.logSingle()

        let entries = try store.allEntries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].count, 1)
        XCTAssertFalse(entries[0].isEstimate, "a single +1 puff is exact, never an estimate")
        XCTAssertEqual(entries[0].timestamp, fixedNow)
        XCTAssertNil(entries[0].sessionId, "no session open -> standalone entry")
    }

    func testLogSingleReturnsWholeDayCount() throws {
        let now = Date()
        let store = InMemoryPuffStore()
        let service = makeService(puffStore: store, now: now)

        XCTAssertEqual(try service.logSingle(), 1)
        XCTAssertEqual(try service.logSingle(), 2, "the return value is the running whole-day count")
    }

    func testLogSingleStampsActiveSessionId() throws {
        let puffStore = InMemoryPuffStore()
        let sessionStore = InMemoryVapeSessionStore()
        let active = VapeSession(startedAt: fixedNow, source: .app)
        try sessionStore.append(active)
        let service = makeService(puffStore: puffStore, sessionStore: sessionStore)

        _ = try service.logSingle()

        XCTAssertEqual(try puffStore.allEntries().first?.sessionId, active.id,
                       "a puff logged while a session is open is stamped with that session id")
    }

    func testLogSingleLeavesSessionIdNilWhenTheOnlySessionIsEnded() throws {
        let puffStore = InMemoryPuffStore()
        let sessionStore = InMemoryVapeSessionStore()
        // An ended session must NOT be treated as active.
        try sessionStore.append(VapeSession(startedAt: fixedNow, endedAt: fixedNow, source: .app))
        let service = makeService(puffStore: puffStore, sessionStore: sessionStore)

        _ = try service.logSingle()

        XCTAssertNil(try puffStore.allEntries().first?.sessionId)
    }

    // MARK: logBatch — +5 estimate

    func testLogBatchAppendsFiveAsAnEstimate() throws {
        let store = InMemoryPuffStore()
        let service = makeService(puffStore: store)

        _ = try service.logBatch()

        let entry = try XCTUnwrap(try store.allEntries().first)
        XCTAssertEqual(entry.count, 5)
        XCTAssertTrue(entry.isEstimate, "a batch of five is an estimate, never presented as exact")
    }

    func testLogBatchStampsActiveSession() throws {
        let puffStore = InMemoryPuffStore()
        let sessionStore = InMemoryVapeSessionStore()
        let active = VapeSession(startedAt: fixedNow, source: .intent)
        try sessionStore.append(active)
        let service = makeService(puffStore: puffStore, sessionStore: sessionStore)

        _ = try service.logBatch()

        XCTAssertEqual(try puffStore.allEntries().first?.sessionId, active.id)
    }

    // MARK: logRetroactive — past estimate, always standalone

    func testLogRetroactiveWritesEstimateAtTheGivenPastTimeAndIsStandalone() throws {
        let puffStore = InMemoryPuffStore()
        let sessionStore = InMemoryVapeSessionStore()
        // Even with a session open, a retroactive entry belongs to its own past
        // moment, never the current session.
        try sessionStore.append(VapeSession(startedAt: fixedNow, source: .app))
        let service = makeService(puffStore: puffStore, sessionStore: sessionStore)
        let past = Date(timeIntervalSince1970: 1_600_000_000)

        try service.logRetroactive(count: 3, at: past)

        let entry = try XCTUnwrap(try puffStore.allEntries().first)
        XCTAssertEqual(entry.count, 3)
        XCTAssertTrue(entry.isEstimate)
        XCTAssertEqual(entry.timestamp, past, "retroactive entries land on the time they happened")
        XCTAssertNil(entry.sessionId, "a retroactive entry is always standalone, never stamped with the open session")
    }

    func testLogRetroactiveClampsCountToAtLeastOne() throws {
        let store = InMemoryPuffStore()
        let service = makeService(puffStore: store)

        try service.logRetroactive(count: 0, at: fixedNow)
        try service.logRetroactive(count: -4, at: fixedNow)

        XCTAssertEqual(try store.allEntries().map(\.count), [1, 1], "counts below one are clamped up to one")
    }

    // MARK: rapid repeats all count (contract §5 — no dedup)

    func testRapidRepeatLoggingAppendsEveryDeliberateCall() throws {
        let store = InMemoryPuffStore()
        let service = makeService(puffStore: store)

        for _ in 0..<10 { _ = try service.logSingle() }

        let entries = try store.allEntries()
        XCTAssertEqual(entries.count, 10, "ten deliberate logs must produce ten entries — no idempotency swallowing")
        XCTAssertTrue(entries.allSatisfy { $0.count == 1 && !$0.isEstimate })
    }

    func testMixedRapidLoggingKeepsEveryEntry() throws {
        let store = InMemoryPuffStore()
        let service = makeService(puffStore: store)

        _ = try service.logSingle()
        _ = try service.logBatch()
        _ = try service.logSingle()

        XCTAssertEqual(try store.allEntries().map(\.count), [1, 5, 1])
    }
}
