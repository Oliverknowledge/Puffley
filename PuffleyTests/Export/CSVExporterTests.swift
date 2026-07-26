import XCTest
@testable import Puffley

/// RFC-4180 CSV serialisation (`docs/phase-7-api-contract.md` §3, acceptance
/// §7.3): exact headers, correct row/column counts, ISO-8601 date fields,
/// `is_estimate` as `true`/`false`, nil `ended_at`/`outcome` as empty fields,
/// `profile.csv` header-only when profile is nil, `\r\n` terminators, and the
/// shared quoting routine.
///
/// The built entities are numeric/UUID/enum/bool/ISO-date, so no field ever
/// needs quoting in normal operation — see `testWellFormedOutputNeedsNoQuoting`.
/// The quoting routine is therefore exercised directly through the one field
/// that can carry arbitrary text, `DailyTarget.source` (a `String`), in
/// `testQuotingWrapsAndDoublesEmbeddedQuotes`.
final class CSVExporterTests: XCTestCase {

    // Whole-second epoch dates → deterministic ISO-8601 strings in GMT.
    private let d0 = Date(timeIntervalSince1970: 0)                 // 1970-01-01T00:00:00Z
    private let d1 = Date(timeIntervalSince1970: 1_600_000_000)     // 2020-09-13T12:26:40Z
    private let d2 = Date(timeIntervalSince1970: 1_600_000_600)     // 2020-09-13T12:36:40Z

    /// Splits a CSV into its records, dropping the trailing empty element left
    /// by the final CRLF. Safe for these tests: fields never contain a bare
    /// `\r\n` (embedded newlines in the quoting test are `\n` only).
    private func records(_ csv: String) -> [String] {
        var parts = csv.components(separatedBy: "\r\n")
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    // MARK: - profile.csv

    func testProfileHeaderAndSingleRow() {
        let profile = ExportBundle.Profile(anchorValue: 12.0, anchorDate: d0,
                                           weeklyReductionRate: 0.1, floorTarget: 5, onboardingComplete: true)
        let rows = records(CSVExporter.profileCSV(profile))
        XCTAssertEqual(rows.first, "anchor_value,anchor_date,weekly_reduction_rate,floor_target,onboarding_complete")
        XCTAssertEqual(rows.count, 2, "header + exactly one data row")
        XCTAssertEqual(rows[1], "12.0,1970-01-01T00:00:00Z,0.1,5,true")
    }

    func testProfileIsHeaderOnlyWhenNil() {
        let rows = records(CSVExporter.profileCSV(nil))
        XCTAssertEqual(rows, ["anchor_value,anchor_date,weekly_reduction_rate,floor_target,onboarding_complete"])
    }

    // MARK: - puffs.csv

    func testPuffsHeaderRowCountColumnsAndIsEstimate() {
        let puffs = [
            ExportBundle.Puff(id: UUID(), timestamp: d1, count: 1, isEstimate: false),
            ExportBundle.Puff(id: UUID(), timestamp: d2, count: 5, isEstimate: true),
        ]
        let rows = records(CSVExporter.puffsCSV(puffs))
        XCTAssertEqual(rows.first, "id,timestamp,count,is_estimate")
        XCTAssertEqual(rows.count, 3, "header + 2 data rows")

        let first = rows[1].components(separatedBy: ",")
        XCTAssertEqual(first.count, 4, "column count matches header")
        XCTAssertEqual(first[1], "2020-09-13T12:26:40Z", "timestamp is ISO-8601")
        XCTAssertEqual(first[2], "1")
        XCTAssertEqual(first[3], "false", "is_estimate renders false")

        let second = rows[2].components(separatedBy: ",")
        XCTAssertEqual(second[3], "true", "is_estimate renders true")
    }

    // MARK: - cravings.csv

    func testCravingsNilEndedAtAndOutcomeRenderEmpty() {
        let open = ExportBundle.Craving(id: UUID(), timestamp: d1, delayMinutes: 5,
                                        startedAt: d1, endedAt: nil, outcome: nil)
        let closed = ExportBundle.Craving(id: UUID(), timestamp: d2, delayMinutes: 10,
                                          startedAt: d2, endedAt: d2, outcome: "resisted")
        let rows = records(CSVExporter.cravingsCSV([open, closed]))
        XCTAssertEqual(rows.first, "id,timestamp,delay_minutes,started_at,ended_at,outcome")

        let openFields = rows[1].components(separatedBy: ",")
        XCTAssertEqual(openFields.count, 6, "column count matches header even with trailing empties")
        XCTAssertEqual(openFields[4], "", "nil ended_at is an empty field")
        XCTAssertEqual(openFields[5], "", "nil outcome is an empty field")

        let closedFields = rows[2].components(separatedBy: ",")
        XCTAssertEqual(closedFields[4], "2020-09-13T12:36:40Z", "ended_at is ISO-8601")
        XCTAssertEqual(closedFields[5], "resisted")
    }

    // MARK: - daily_targets.csv

    func testDailyTargetsHeaderRowsAndISODate() {
        let targets = [
            ExportBundle.DailyTarget(date: d1, value: 30, source: "curveMaterialised"),
            ExportBundle.DailyTarget(date: d2, value: 29, source: "reflectionConfirm"),
        ]
        let rows = records(CSVExporter.dailyTargetsCSV(targets))
        XCTAssertEqual(rows.first, "date,value,source")
        XCTAssertEqual(rows.count, 3)
        let fields = rows[1].components(separatedBy: ",")
        XCTAssertEqual(fields.count, 3)
        XCTAssertEqual(fields[0], "2020-09-13T12:26:40Z")
        XCTAssertEqual(fields[2], "curveMaterialised", "unquoted — no special characters")
    }

    // MARK: - Line terminators

    func testLinesAreTerminatedByCRLF() {
        let csv = CSVExporter.puffsCSV([
            ExportBundle.Puff(id: UUID(), timestamp: d1, count: 1, isEstimate: false),
        ])
        XCTAssertTrue(csv.hasSuffix("\r\n"), "final record is CRLF-terminated too")
        let withoutCRLF = csv.replacingOccurrences(of: "\r\n", with: "")
        XCTAssertFalse(withoutCRLF.contains("\n"), "no bare LF line endings")
        XCTAssertFalse(withoutCRLF.contains("\r"), "no bare CR line endings")
    }

    // MARK: - RFC-4180 quoting

    /// The built entities never require quoting, so assert the routine produces
    /// bare, well-formed output for them.
    func testWellFormedOutputNeedsNoQuoting() {
        let csv = CSVExporter.dailyTargetsCSV([
            ExportBundle.DailyTarget(date: d1, value: 30, source: "behaviouralReanchor"),
        ])
        XCTAssertFalse(csv.contains("\""), "no field needed quoting")
    }

    /// Exercises the shared quoting routine directly through `source` — the one
    /// field able to hold arbitrary text. A value containing a comma, a double
    /// quote, and a newline must be wrapped in double quotes with the embedded
    /// quote doubled (contract §3, acceptance §7.3).
    func testQuotingWrapsAndDoublesEmbeddedQuotes() {
        let source = "a,\"b\nc"   // comma + quote + newline
        let csv = CSVExporter.dailyTargetsCSV([
            ExportBundle.DailyTarget(date: d0, value: 7, source: source),
        ])
        // Expected field: "a,""b\nc"  (wrapped, internal " doubled, \n kept).
        XCTAssertTrue(csv.contains("\"a,\"\"b\nc\""),
                      "field with special characters must be quoted and internal quotes doubled")
        // The whole data record, including the ISO date and value, in order.
        XCTAssertTrue(csv.contains("1970-01-01T00:00:00Z,7,\"a,\"\"b\nc\"\r\n"))
    }

    func testQuotingLeavesPlainCommaFreeValuesBare() {
        let csv = CSVExporter.dailyTargetsCSV([
            ExportBundle.DailyTarget(date: d0, value: 7, source: "plain"),
        ])
        XCTAssertTrue(csv.contains("1970-01-01T00:00:00Z,7,plain\r\n"))
    }
}
