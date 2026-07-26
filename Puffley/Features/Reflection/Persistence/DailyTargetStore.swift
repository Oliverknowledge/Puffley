import Foundation

/// Storage abstraction for `DailyTargetRecord`. One record per calendar
/// day — `upsert` replaces the day's record, except a `.curveMaterialised`
/// record is immutable once written (rule 4 / the S8 safety): materialisation
/// writes today, reflection writes tomorrow, so under normal operation the
/// two never target the same day, but this guard makes the invariant hold
/// even if a caller ever gets that wrong.
public protocol DailyTargetStore: Sendable {
    func records() throws -> [DailyTargetRecord]
    func record(onDayOf date: Date, calendar: Calendar) throws -> DailyTargetRecord?
    func upsert(_ record: DailyTargetRecord, calendar: Calendar) throws
    func reflectionDone(onDayOf date: Date, calendar: Calendar) throws -> Bool
}

extension DailyTargetStore {
    /// Ensures a persisted record exists for `date` — a past-or-present
    /// day being computed, logged, or otherwise rendered. Idempotent: a
    /// record already present for the day (of any source) is left exactly
    /// as-is and its value returned, so this can never clobber a
    /// reflection or behavioural record that already governs the day.
    /// First call for the day writes `.curveMaterialised` from the curve.
    @discardableResult
    public func materialise(on date: Date, plan: TaperPlan, calendar: Calendar = .current) throws -> Int {
        if let existing = try record(onDayOf: date, calendar: calendar) {
            return existing.value
        }
        let value = TaperCurve.curveTarget(on: date, plan: plan, calendar: calendar)
        try upsert(DailyTargetRecord(date: calendar.startOfDay(for: date), value: value, source: .curveMaterialised),
                  calendar: calendar)
        return value
    }
}

/// In-memory conformance for tests and SwiftUI previews. No persistence
/// across process launches by design.
public final class InMemoryDailyTargetStore: DailyTargetStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [DailyTargetRecord] = []

    public init() {}

    public func records() throws -> [DailyTargetRecord] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    public func record(onDayOf date: Date, calendar: Calendar) throws -> DailyTargetRecord? {
        lock.lock(); defer { lock.unlock() }
        let day = calendar.startOfDay(for: date)
        return items.first { calendar.startOfDay(for: $0.date) == day }
    }

    public func upsert(_ record: DailyTargetRecord, calendar: Calendar) throws {
        lock.lock(); defer { lock.unlock() }
        let day = calendar.startOfDay(for: record.date)
        if let existing = items.first(where: { calendar.startOfDay(for: $0.date) == day }),
           existing.source == .curveMaterialised {
            // Immutable once written — never let a later write (of any
            // source, including another materialisation) rewrite it.
            return
        }
        items.removeAll { calendar.startOfDay(for: $0.date) == day }
        items.append(DailyTargetRecord(id: record.id, date: day, value: record.value, source: record.source))
    }

    public func reflectionDone(onDayOf date: Date, calendar: Calendar) throws -> Bool {
        lock.lock(); defer { lock.unlock() }
        let next = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: date) ?? date)
        return items.contains {
            calendar.startOfDay(for: $0.date) == next
                && ($0.source == .reflectionConfirm || $0.source == .reflectionOverride)
        }
    }
}
