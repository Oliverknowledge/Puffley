import XCTest
import SwiftData
@testable import Puffley

/// Round-trip behaviour, run against both conforming stores so the two
/// implementations can't drift apart. Mirrors `OnboardingStoreTests`.
final class PuffStoreTests: XCTestCase {

    private func makeSwiftDataStore() throws -> SwiftDataPuffStore {
        let schema = Schema([PuffEntryModel.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return SwiftDataPuffStore(container: container)
    }

    private func allStores() throws -> [(name: String, store: PuffStore)] {
        [
            ("InMemory", InMemoryPuffStore()),
            ("SwiftData", try makeSwiftDataStore()),
        ]
    }

    func testUnloggedDayHasNoRowsAndYieldsAnEmptyList() throws {
        let now = Date()
        for (name, store) in try allStores() {
            XCTAssertEqual(try store.entries(onDayOf: now, calendar: .current), [], name)
            XCTAssertEqual(try store.allEntries(), [], name)
        }
    }

    func testAppendThenEntriesOnDayOfReturnsIt() throws {
        let now = Date()
        for (name, store) in try allStores() {
            let entry = PuffEntry(timestamp: now, count: 3, isEstimate: true)
            try store.append(entry)
            XCTAssertEqual(try store.entries(onDayOf: now, calendar: .current), [entry], name)
        }
    }

    func testEntriesOnDayOfExcludesOtherDays() throws {
        let now = Date()
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        for (name, store) in try allStores() {
            try store.append(PuffEntry(timestamp: yesterday, count: 9, isEstimate: false))
            XCTAssertEqual(try store.entries(onDayOf: now, calendar: calendar), [], name)
            XCTAssertEqual(try store.allEntries().count, 1, "the entry itself is still persisted, just not grouped into today — \(name)")
        }
    }

    func testRemoveDeletesOnlyTheMatchingEntry() throws {
        let now = Date()
        for (name, store) in try allStores() {
            let keep = PuffEntry(timestamp: now, count: 1, isEstimate: false)
            let drop = PuffEntry(timestamp: now, count: 5, isEstimate: true)
            try store.append(keep)
            try store.append(drop)

            try store.remove(id: drop.id)

            XCTAssertEqual(try store.allEntries(), [keep], name)
        }
    }

    func testRemoveOfAnUnknownIDIsANoOp() throws {
        let now = Date()
        for (name, store) in try allStores() {
            let entry = PuffEntry(timestamp: now, count: 1, isEstimate: false)
            try store.append(entry)

            try store.remove(id: UUID())

            XCTAssertEqual(try store.allEntries(), [entry], name)
        }
    }

    /// Real relaunch simulation: a brand-new `ModelContainer`/store over
    /// the SAME on-disk file, not just a reused in-memory instance.
    func testSwiftDataPersistenceSurvivesANewContainerOverTheSameFile() throws {
        let schema = Schema([PuffEntryModel.self])
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("puff-roundtrip-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let configuration = ModelConfiguration(schema: schema, url: url)

        let firstContainer = try ModelContainer(for: schema, configurations: [configuration])
        let firstStore = SwiftDataPuffStore(container: firstContainer)
        let entry = PuffEntry(timestamp: Date(), count: 3, isEstimate: true)
        try firstStore.append(entry)

        let secondContainer = try ModelContainer(for: schema, configurations: [configuration])
        let secondStore = SwiftDataPuffStore(container: secondContainer)

        XCTAssertEqual(try secondStore.allEntries(), [entry])
    }
}
