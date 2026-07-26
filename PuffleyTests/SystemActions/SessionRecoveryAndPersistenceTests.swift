import XCTest
import SwiftData
@testable import Puffley

/// Midnight auto-close recovery (contract §1) and real SwiftData persistence for
/// sessions and the new `PuffEntry.sessionId`. "Real relaunch" here means a
/// brand-new `ModelContainer` opened over the SAME on-disk file — the second
/// container has never seen the object graph the first wrote.
final class SessionRecoveryAndPersistenceTests: XCTestCase {

    private var calendar: Calendar { Calendar(identifier: .gregorian) }

    // MARK: temp on-disk containers

    private func temporaryURL(_ prefix: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString).store")
    }
    private func cleanUp(_ url: URL) {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(at: URL(fileURLWithPath: url.path + suffix)) }
    }
    private func sessionContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([VapeSessionModel.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    }
    private func puffContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([PuffEntryModel.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    }

    // MARK: midnight recovery (contract §1)

    func testStaleSessionFromYesterdayIsLazilyClosedToEndOfItsStartDay() throws {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let sessionStore = InMemoryVapeSessionStore()
        let puffStore = InMemoryPuffStore()
        let service = SessionService(sessionStore: sessionStore, puffStore: puffStore, clock: { today })
        // A session opened yesterday, never ended.
        try sessionStore.append(VapeSession(startedAt: yesterday, source: .app))

        try service.recoverStaleSessions(calendar: calendar)

        let recovered = try XCTUnwrap(try sessionStore.all().first)
        XCTAssertNotNil(recovered.endedAt, "a stale open session is auto-closed")
        let expectedEnd = calendar.date(byAdding: DateComponents(day: 1, second: -1),
                                        to: calendar.startOfDay(for: yesterday))!
        XCTAssertEqual(recovered.endedAt, expectedEnd, "closed at 23:59:59 of its start day")
        XCTAssertNil(try sessionStore.activeSession(), "no active session remains after recovery")
    }

    func testRecoveryAddsNoEstimateDelta() throws {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let sessionStore = InMemoryVapeSessionStore()
        let puffStore = InMemoryPuffStore()
        let session = VapeSession(startedAt: yesterday, source: .app)
        try sessionStore.append(session)
        try puffStore.append(PuffEntry(timestamp: yesterday, count: 2, isEstimate: false, sessionId: session.id))
        let service = SessionService(sessionStore: sessionStore, puffStore: puffStore, clock: { today })

        try service.recoverStaleSessions(calendar: calendar)

        XCTAssertEqual(try puffStore.allEntries().count, 1, "recovery never fabricates an estimate delta")
        XCTAssertFalse(try XCTUnwrap(try sessionStore.all().first).isEstimated)
    }

    func testTodaysOpenSessionIsNotClosedByRecovery() throws {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        let noonToday = calendar.date(byAdding: .hour, value: 12, to: today)!
        let sessionStore = InMemoryVapeSessionStore()
        let service = SessionService(sessionStore: sessionStore, puffStore: InMemoryPuffStore(), clock: { today })
        try sessionStore.append(VapeSession(startedAt: noonToday, source: .app))

        try service.recoverStaleSessions(calendar: calendar)

        XCTAssertNotNil(try sessionStore.activeSession(), "a session opened today stays open")
    }

    func testRecoveryIsSafeToRunRepeatedly() throws {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let sessionStore = InMemoryVapeSessionStore()
        let service = SessionService(sessionStore: sessionStore, puffStore: InMemoryPuffStore(), clock: { today })
        try sessionStore.append(VapeSession(startedAt: yesterday, source: .app))

        try service.recoverStaleSessions(calendar: calendar)
        let afterFirst = try XCTUnwrap(try sessionStore.all().first).endedAt
        try service.recoverStaleSessions(calendar: calendar)

        XCTAssertEqual(try XCTUnwrap(try sessionStore.all().first).endedAt, afterFirst,
                       "already-closed sessions are left untouched on a second pass")
    }

    // MARK: midnight-spanning — each puff counts on its own calendar day

    func testSpanningSessionCountsEachPuffOnItsRealDay() throws {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        let lateYesterday = calendar.date(byAdding: DateComponents(hour: -1), to: today)!  // 23:00 prev day
        let earlyToday = calendar.date(byAdding: DateComponents(hour: 1), to: today)!       // 01:00 today
        let puffStore = InMemoryPuffStore()
        let sessionStore = InMemoryVapeSessionStore()
        let session = VapeSession(startedAt: lateYesterday, source: .app)
        try sessionStore.append(session)
        try puffStore.append(PuffEntry(timestamp: lateYesterday, count: 1, isEstimate: false, sessionId: session.id))
        try puffStore.append(PuffEntry(timestamp: earlyToday, count: 1, isEstimate: false, sessionId: session.id))

        // Each puff keeps its own date, so day grouping splits them...
        XCTAssertEqual(try puffStore.entries(onDayOf: lateYesterday, calendar: calendar).count, 1)
        XCTAssertEqual(try puffStore.entries(onDayOf: earlyToday, calendar: calendar).count, 1)
        // ...while the session total still sums both.
        let service = SessionService(sessionStore: sessionStore, puffStore: puffStore, clock: { today })
        XCTAssertEqual(try service.loggedPuffCount(inSession: session.id), 2)
    }

    // MARK: SwiftData — session recovery survives a real relaunch

    func testStaleSessionRecoveryPersistsAcrossANewContainer() throws {
        let url = temporaryURL("sessions-recovery")
        defer { cleanUp(url) }
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000))
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!

        // Launch 1: open a stale session, then recover it.
        let store1 = SwiftDataVapeSessionStore(container: try sessionContainer(at: url))
        try store1.append(VapeSession(startedAt: yesterday, source: .intent))
        let service = SessionService(sessionStore: store1, puffStore: InMemoryPuffStore(), clock: { today })
        try service.recoverStaleSessions(calendar: calendar)

        // Launch 2: brand-new container over the same file.
        let store2 = SwiftDataVapeSessionStore(container: try sessionContainer(at: url))
        XCTAssertNil(try store2.activeSession(), "the auto-close survived the relaunch")
        XCTAssertNotNil(try XCTUnwrap(try store2.all().first).endedAt)
    }

    func testActiveSessionSurvivesRelaunchAsActive() throws {
        let url = temporaryURL("sessions-active")
        defer { cleanUp(url) }
        let store1 = SwiftDataVapeSessionStore(container: try sessionContainer(at: url))
        let started = try SessionService(sessionStore: store1, puffStore: InMemoryPuffStore()).start(source: .app)

        let store2 = SwiftDataVapeSessionStore(container: try sessionContainer(at: url))
        XCTAssertEqual(try store2.activeSession()?.id, started.id, "an open session is still open after relaunch")
    }

    // MARK: PuffEntry.sessionId round-trips through SwiftData

    func testPuffEntrySessionIdRoundTripsThroughSwiftData() throws {
        let url = temporaryURL("puff-sessionid")
        defer { cleanUp(url) }
        let sessionId = UUID()

        let store1 = SwiftDataPuffStore(container: try puffContainer(at: url))
        try store1.append(PuffEntry(timestamp: Date(), count: 1, isEstimate: false, sessionId: sessionId))
        try store1.append(PuffEntry(timestamp: Date(), count: 1, isEstimate: false, sessionId: nil))

        let store2 = SwiftDataPuffStore(container: try puffContainer(at: url))
        XCTAssertEqual(try store2.entries(inSession: sessionId).count, 1,
                       "sessionId persisted; standalone entry excluded")
        XCTAssertEqual(try store2.entries(inSession: sessionId).first?.sessionId, sessionId)
        XCTAssertEqual(try store2.allEntries().count, 2)
        XCTAssertEqual(try store2.allEntries().filter { $0.sessionId == nil }.count, 1,
                       "the standalone entry's nil sessionId also round-trips")
    }
}
