import XCTest
import SwiftData
@testable import Puffley

/// Round-trip and invariant behaviour, run against both conforming stores
/// so the two implementations can't drift apart — mirrors the pattern in
/// `PuffleyTests/Onboarding/Domain/OnboardingStoreTests.swift`.
final class DailyTargetStoreTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

    private func makeSwiftDataContainer() throws -> ModelContainer {
        let schema = Schema([DailyTargetRecordModel.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func allStores() throws -> [(name: String, store: DailyTargetStore)] {
        [
            ("InMemory", InMemoryDailyTargetStore()),
            ("SwiftData", SwiftDataDailyTargetStore(container: try makeSwiftDataContainer())),
        ]
    }

    // MARK: Basic round-trip

    func testUpsertThenRecordOnDayOfReturnsTheStoredValue() throws {
        for (name, store) in try allStores() {
            let day = calendar.startOfDay(for: referenceDate)
            try store.upsert(DailyTargetRecord(date: day, value: 42, source: .curveMaterialised), calendar: calendar)

            let fetched = try store.record(onDayOf: referenceDate, calendar: calendar)
            XCTAssertEqual(fetched?.value, 42, name)
            XCTAssertEqual(fetched?.source, .curveMaterialised, name)
        }
    }

    func testRecordOnDayOfReturnsNilWhenNothingIsStored() throws {
        for (name, store) in try allStores() {
            XCTAssertNil(try store.record(onDayOf: referenceDate, calendar: calendar), name)
        }
    }

    func testOnlyOneRecordPerCalendarDayUpsertReplaces() throws {
        for (name, store) in try allStores() {
            let day = calendar.startOfDay(for: referenceDate)
            try store.upsert(DailyTargetRecord(date: day, value: 10, source: .reflectionOverride), calendar: calendar)
            try store.upsert(DailyTargetRecord(date: day, value: 20, source: .reflectionOverride), calendar: calendar)

            let all = try store.records()
            XCTAssertEqual(all.count, 1, name)
            XCTAssertEqual(all.first?.value, 20, name)
        }
    }

    // MARK: Immutability of a materialised record — rule 4 / S8 safety

    func testACurveMaterialisedRecordCannotBeOverwrittenByAnyLaterUpsert() throws {
        for (name, store) in try allStores() {
            let day = calendar.startOfDay(for: referenceDate)
            try store.upsert(DailyTargetRecord(date: day, value: 15, source: .curveMaterialised), calendar: calendar)

            // A later write for the same day — even a legitimate-looking
            // reflection/behavioural record — must not clobber it.
            try store.upsert(DailyTargetRecord(date: day, value: 99, source: .behaviouralReanchor), calendar: calendar)
            try store.upsert(DailyTargetRecord(date: day, value: 1, source: .reflectionOverride), calendar: calendar)

            let fetched = try store.record(onDayOf: referenceDate, calendar: calendar)
            XCTAssertEqual(fetched?.value, 15, name)
            XCTAssertEqual(fetched?.source, .curveMaterialised, name)
        }
    }

    func testANonMaterialisedRecordCanStillBeReplaced() throws {
        for (name, store) in try allStores() {
            let day = calendar.startOfDay(for: referenceDate)
            try store.upsert(DailyTargetRecord(date: day, value: 8, source: .reflectionConfirm), calendar: calendar)
            try store.upsert(DailyTargetRecord(date: day, value: 8, source: .behaviouralReanchor), calendar: calendar)

            let fetched = try store.record(onDayOf: referenceDate, calendar: calendar)
            XCTAssertEqual(fetched?.source, .behaviouralReanchor, name)
        }
    }

    // MARK: reflectionDone

    func testReflectionDoneIsTrueOnlyWhenTomorrowHasAReflectionRecord() throws {
        for (name, store) in try allStores() {
            XCTAssertFalse(try store.reflectionDone(onDayOf: referenceDate, calendar: calendar), name)

            let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: referenceDate)!)
            try store.upsert(DailyTargetRecord(date: tomorrow, value: 10, source: .reflectionConfirm), calendar: calendar)

            XCTAssertTrue(try store.reflectionDone(onDayOf: referenceDate, calendar: calendar), name)
        }
    }

    func testReflectionDoneIsFalseForAMaterialisedOrBehaviouralRecordOnTomorrow() throws {
        for (name, store) in try allStores() {
            let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: referenceDate)!)
            try store.upsert(DailyTargetRecord(date: tomorrow, value: 10, source: .curveMaterialised), calendar: calendar)

            XCTAssertFalse(try store.reflectionDone(onDayOf: referenceDate, calendar: calendar), name)
        }
    }

    // MARK: materialise(on:plan:calendar:) — the DailyTargetStore extension

    func testMaterialiseWritesTheCurveValueOnFirstCallOnly() throws {
        for (name, store) in try allStores() {
            let plan = TaperPlan(anchorValue: 60, anchorDate: calendar.startOfDay(for: referenceDate),
                                 weeklyReductionRate: 0.10, floorTarget: 1)

            let first = try store.materialise(on: referenceDate, plan: plan, calendar: calendar)
            XCTAssertEqual(first, TaperCurve.curveTarget(on: referenceDate, plan: plan, calendar: calendar), name)

            let stored = try store.record(onDayOf: referenceDate, calendar: calendar)
            XCTAssertEqual(stored?.source, .curveMaterialised, name)

            // A second call for the same day must not write again — idempotent.
            let second = try store.materialise(on: referenceDate, plan: plan, calendar: calendar)
            XCTAssertEqual(second, first, name)
            XCTAssertEqual(try store.records().filter {
                calendar.isDate($0.date, inSameDayAs: referenceDate)
            }.count, 1, name)
        }
    }

    func testMaterialiseNeverClobbersAnExistingReflectionRecordForTheDay() throws {
        for (name, store) in try allStores() {
            let plan = TaperPlan(anchorValue: 60, anchorDate: calendar.startOfDay(for: referenceDate),
                                 weeklyReductionRate: 0.10, floorTarget: 1)
            let day = calendar.startOfDay(for: referenceDate)
            // Simulates yesterday's reflection having already set today's target.
            try store.upsert(DailyTargetRecord(date: day, value: 7, source: .reflectionOverride), calendar: calendar)

            let materialised = try store.materialise(on: referenceDate, plan: plan, calendar: calendar)

            XCTAssertEqual(materialised, 7, name)
            XCTAssertEqual(try store.record(onDayOf: referenceDate, calendar: calendar)?.source, .reflectionOverride, name)
        }
    }

    // MARK: SwiftData persistence survives a new store over the same file

    func testSwiftDataStoreSurvivesReopeningTheSameContainer() throws {
        let schema = Schema([DailyTargetRecordModel.self])
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("daily-target-store-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("DailyTarget.sqlite")

        let day = calendar.startOfDay(for: referenceDate)

        do {
            let configuration = ModelConfiguration(schema: schema, url: url)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let store = SwiftDataDailyTargetStore(container: container)
            try store.upsert(DailyTargetRecord(date: day, value: 33, source: .reflectionConfirm), calendar: calendar)
        }

        let configuration = ModelConfiguration(schema: schema, url: url)
        let reopenedContainer = try ModelContainer(for: schema, configurations: [configuration])
        let reopenedStore = SwiftDataDailyTargetStore(container: reopenedContainer)

        let fetched = try reopenedStore.record(onDayOf: referenceDate, calendar: calendar)
        XCTAssertEqual(fetched?.value, 33)
        XCTAssertEqual(fetched?.source, .reflectionConfirm)
    }
}
