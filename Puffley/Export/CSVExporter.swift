import Foundation

/// RFC-4180 CSV serialisation for the export entities (contract §3): UTF-8,
/// `\r\n` terminators, a header row per file, one shared quoting routine, and
/// ISO-8601 date strings. One flat file per list entity.
public enum CSVExporter {

    // MARK: - Shared primitives

    /// RFC-4180 line terminator.
    private static let crlf = "\r\n"

    /// ISO-8601 string matching `JSONEncoder`'s `.iso8601` strategy (internet
    /// date-time, e.g. `2026-07-20T12:34:56Z`) so the CSV date strings are
    /// identical to the JSON ones (contract §3). A fresh formatter per call
    /// keeps this `enum` free of non-`Sendable` shared state; the data is tiny.
    private static func iso(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    /// The single shared quoting routine (contract §3): a field is wrapped in
    /// double quotes iff it contains `,`, `"`, `\r`, or `\n`; embedded `"` are
    /// doubled.
    private static func quote(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\r") || field.contains("\n") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    /// Joins already-stringified fields into one RFC-4180 record.
    private static func row(_ fields: [String]) -> String {
        fields.map(quote).joined(separator: ",")
    }

    /// Assembles a file: header row + data rows, each terminated by CRLF
    /// (including the final row).
    private static func file(header: String, rows: [[String]]) -> String {
        ([header] + rows.map(row)).map { $0 + crlf }.joined()
    }

    // MARK: - Files

    /// `profile.csv` — header plus exactly one data row, or header-only when
    /// `profile == nil` (contract §3).
    public static func profileCSV(_ profile: ExportBundle.Profile?) -> String {
        let header = "anchor_value,anchor_date,weekly_reduction_rate,floor_target,onboarding_complete"
        guard let profile else { return file(header: header, rows: []) }
        let row = [
            String(profile.anchorValue),
            iso(profile.anchorDate),
            String(profile.weeklyReductionRate),
            String(profile.floorTarget),
            String(profile.onboardingComplete),
        ]
        return file(header: header, rows: [row])
    }

    public static func puffsCSV(_ puffs: [ExportBundle.Puff]) -> String {
        let header = "id,timestamp,count,is_estimate"
        let rows = puffs.map { puff in
            [
                puff.id.uuidString,
                iso(puff.timestamp),
                String(puff.count),
                String(puff.isEstimate),
            ]
        }
        return file(header: header, rows: rows)
    }

    public static func cravingsCSV(_ cravings: [ExportBundle.Craving]) -> String {
        let header = "id,timestamp,delay_minutes,started_at,ended_at,outcome"
        let rows = cravings.map { craving in
            [
                craving.id.uuidString,
                iso(craving.timestamp),
                String(craving.delayMinutes),
                iso(craving.startedAt),
                craving.endedAt.map(iso) ?? "",
                craving.outcome ?? "",
            ]
        }
        return file(header: header, rows: rows)
    }

    public static func dailyTargetsCSV(_ targets: [ExportBundle.DailyTarget]) -> String {
        let header = "date,value,source"
        let rows = targets.map { target in
            [
                iso(target.date),
                String(target.value),
                target.source,
            ]
        }
        return file(header: header, rows: rows)
    }
}
