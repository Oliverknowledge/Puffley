import XCTest
import SwiftData
@testable import Puffley

/// Round-trip behaviour, run against both conforming stores so the two
/// implementations can't drift apart. Mirrors `PuffStoreTests`.
final class CravingStoreTests: XCTestCase {

    private func makeSwiftDataStore() throws -> SwiftDataCravingStore {
        let schema = Schema([CravingModel.self, CravingSettingsRecord.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return SwiftDataCravingStore(container: container)
    }

    private func allStores() throws -> [(name: String, store: CravingStore)] {
        [
            ("InMemory", InMemoryCravingStore()),
            ("SwiftData", try makeSwiftDataStore()),
        ]
    }

    private func makeCraving(startedAt: Date = Date(), delayMinutes: Int = 5) -> Craving {
        Craving(timestamp: startedAt, delayMinutes: delayMinutes, startedAt: startedAt)
    }

    func testUnusedStoreHasNoCravingsAndNoLastUsedDuration() throws {
        for (name, store) in try allStores() {
            XCTAssertEqual(try store.all(), [], name)
            XCTAssertNil(try store.lastUsedDuration(), name)
        }
    }

    func testAppendThenAllReturnsIt() throws {
        for (name, store) in try allStores() {
            let craving = makeCraving()
            try store.append(craving)
            XCTAssertEqual(try store.all(), [craving], name)
        }
    }

    func testUpdatePersistsOutcomeAndEndedAt() throws {
        for (name, store) in try allStores() {
            var craving = makeCraving()
            try store.append(craving)

            craving.endedAt = craving.startedAt.addingTimeInterval(60)
            craving.outcome = .resisted
            try store.update(craving)

            let fetched = try store.all().first
            XCTAssertEqual(fetched?.outcome, .resisted, name)
            XCTAssertEqual(fetched?.endedAt, craving.endedAt, name)
        }
    }

    func testUpdateOfAnUnknownIDIsANoOp() throws {
        for (name, store) in try allStores() {
            let craving = makeCraving()
            try store.append(craving)

            var unknown = makeCraving()
            unknown.outcome = .gaveIn
            try store.update(unknown) // unknown.id was never appended

            XCTAssertEqual(try store.all(), [craving], name)
        }
    }

    /// Two independent cravings: updating one by id must never touch the
    /// other, in either direction.
    func testUpdateByIdOnlyTouchesTheMatchingCraving() throws {
        for (name, store) in try allStores() {
            var first = makeCraving(startedAt: Date(timeIntervalSince1970: 1000))
            var second = makeCraving(startedAt: Date(timeIntervalSince1970: 2000))
            try store.append(first)
            try store.append(second)

            first.outcome = .resisted
            first.endedAt = first.startedAt.addingTimeInterval(30)
            try store.update(first)

            let all = try store.all()
            XCTAssertEqual(all.first(where: { $0.id == first.id })?.outcome, .resisted, name)
            XCTAssertNil(all.first(where: { $0.id == second.id })?.outcome, "the other craving must be untouched — \(name)")
            XCTAssertNil(all.first(where: { $0.id == second.id })?.endedAt, name)

            second = all.first(where: { $0.id == second.id })!
            second.outcome = .gaveIn
            try store.update(second)

            let allAfter = try store.all()
            XCTAssertEqual(allAfter.first(where: { $0.id == second.id })?.outcome, .gaveIn, name)
            XCTAssertEqual(allAfter.first(where: { $0.id == first.id })?.outcome, .resisted,
                            "updating second must not revert first — \(name)")
        }
    }

    func testSetLastUsedDurationThenLastUsedDurationReturnsIt() throws {
        for (name, store) in try allStores() {
            try store.setLastUsedDuration(.ten)
            XCTAssertEqual(try store.lastUsedDuration(), .ten, name)

            try store.setLastUsedDuration(.two)
            XCTAssertEqual(try store.lastUsedDuration(), .two, "\(name) — overwrites, doesn't accumulate")
        }
    }

    /// Real relaunch simulation: a brand-new `ModelContainer`/store over the
    /// SAME on-disk file, not just a reused in-memory instance. Covers both
    /// craving persistence and last-used-duration persistence (rule 7).
    func testSwiftDataPersistenceSurvivesANewContainerOverTheSameFile() async throws {
        let schema = Schema([CravingModel.self, CravingSettingsRecord.self])
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("craving-roundtrip-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let configuration = ModelConfiguration(schema: schema, url: url)

        let firstContainer = try ModelContainer(for: schema, configurations: [configuration])
        let firstStore = SwiftDataCravingStore(container: firstContainer)
        let craving = makeCraving(delayMinutes: 10)
        try firstStore.append(craving)
        try firstStore.setLastUsedDuration(.ten)

        let secondContainer = try ModelContainer(for: schema, configurations: [configuration])
        let secondStore = SwiftDataCravingStore(container: secondContainer)

        XCTAssertEqual(try secondStore.all(), [craving])
        // The last-used duration still round-trips through a brand-new container
        // over the same on-disk file (the relaunch scenario). The craving-
        // recommendation rework replaced the duration picker with the Recovery
        // Engine recommendation, so `CravingState` no longer prefills a
        // `selectedDuration` from this value — the store-level persistence proved
        // here is the durable behaviour that outlived the picker.
        XCTAssertEqual(try secondStore.lastUsedDuration(), .ten)
    }

    /// A naturally-completed-then-dismissed session (endedAt set, outcome nil,
    /// endedAt at/after the full delay) must survive relaunch and still read as
    /// *completed* — the persistence half of the `endedAt` remediation.
    func testCompletedThenDismissedSessionSurvivesRelaunchAsCompleted() throws {
        let schema = Schema([CravingModel.self, CravingSettingsRecord.self])
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("craving-completed-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let configuration = ModelConfiguration(schema: schema, url: url)

        let start = Date(timeIntervalSince1970: 1_704_110_400)
        var craving = makeCraving(startedAt: start, delayMinutes: 5)

        let firstContainer = try ModelContainer(for: schema, configurations: [configuration])
        let firstStore = SwiftDataCravingStore(container: firstContainer)
        try firstStore.append(craving)
        // Timer ran to zero, user dismissed 20s later without answering.
        craving.endedAt = start.addingTimeInterval(5 * 60 + 20)
        try firstStore.update(craving)

        let secondContainer = try ModelContainer(for: schema, configurations: [configuration])
        let secondStore = SwiftDataCravingStore(container: secondContainer)
        let restored = try XCTUnwrap(try secondStore.all().first)

        XCTAssertEqual(restored.endedAt, craving.endedAt, "endedAt must survive relaunch")
        XCTAssertNil(restored.outcome, "a dismissed session has no outcome")
        XCTAssertTrue(DelayTimer.isComplete(startedAt: restored.startedAt,
                                            minutes: restored.delayMinutes,
                                            now: restored.endedAt!),
                      "restored session must still read as completed, not cancelled")
    }
}
