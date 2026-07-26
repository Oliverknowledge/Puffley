import Foundation

/// The riskiest time-of-day window the engine can defensibly name (contract §1.4).
/// A bucket, never a point — rendered like "4–6 PM". `nil` `RiskWindow` on the
/// insight means nothing was safe to display; the engine never invents one.
public struct RiskWindow: Equatable, Sendable {
    public let startHour: Int       // 0...22, a multiple of bucketHours
    public let endHour: Int         // startHour + bucketHours (may be 24)
    public let eventCount: Int      // events in this bucket (c1)
    public let distinctDays: Int    // distinct calendar days contributing
    public let runnerUpCount: Int   // second-highest bucket (c2)

    public init(startHour: Int, endHour: Int, eventCount: Int, distinctDays: Int, runnerUpCount: Int) {
        self.startHour = startHour
        self.endHour = endHour
        self.eventCount = eventCount
        self.distinctDays = distinctDays
        self.runnerUpCount = runnerUpCount
    }
}

/// Quiet confidence indicator (contract §2). `.insufficient` ⇒ no window shown.
public enum InsightConfidence: Equatable, Sendable { case insufficient, tentative, established }

/// Whether logging has been consistent enough to attach any encouraging framing
/// or the preparedness comparison (contract §3b). `.unstable` never blocks the
/// risk window itself — an observed cluster asserts nothing about improvement.
public enum LoggingConsistency: Equatable, Sendable { case unknown, stable, unstable }

/// Coarse data-availability state, independent of dominance, so the UI can tell
/// "still learning" (`.sparse`) from "learning, no single window stands out yet"
/// (`.sufficient` with `riskWindow == nil`).
public enum DataState: Equatable, Sendable { case empty, sparse, sufficient }

/// Backing for the "How was this calculated?" evidence sheet (contract §1.4).
/// Every number the copy layer may show lives here — copy never fabricates one.
public struct InsightEvidence: Equatable, Sendable {
    public let totalEvents: Int
    public let observationSpanDays: Int     // first event day … now, inclusive
    public let loggedDays: Int              // distinct days with ≥1 event
    public let bucketCounts: [Int]          // 12 entries (index = bucket)
    public let bucketHours: Int

    public init(totalEvents: Int, observationSpanDays: Int, loggedDays: Int,
                bucketCounts: [Int], bucketHours: Int) {
        self.totalEvents = totalEvents
        self.observationSpanDays = observationSpanDays
        self.loggedDays = loggedDays
        self.bucketCounts = bucketCounts
        self.bucketHours = bucketHours
    }

    public static let empty = InsightEvidence(totalEvents: 0, observationSpanDays: 0,
                                              loggedDays: 0, bucketCounts: Array(repeating: 0, count: 12),
                                              bucketHours: 2)
}

/// The engine's whole output (contract §1.4). Pure, `Equatable`, no SwiftUI.
public struct RecoveryInsight: Equatable, Sendable {
    public let riskWindow: RiskWindow?
    public let confidence: InsightConfidence
    public let loggingConsistency: LoggingConsistency
    public let dataState: DataState
    public let comparison: PreparednessComparison?
    public let evidence: InsightEvidence

    public init(riskWindow: RiskWindow?, confidence: InsightConfidence,
                loggingConsistency: LoggingConsistency, dataState: DataState,
                comparison: PreparednessComparison?, evidence: InsightEvidence) {
        self.riskWindow = riskWindow
        self.confidence = confidence
        self.loggingConsistency = loggingConsistency
        self.dataState = dataState
        self.comparison = comparison
        self.evidence = evidence
    }

    /// The honest "nothing to say yet" value — no window, insufficient, empty.
    public static let empty = RecoveryInsight(
        riskWindow: nil, confidence: .insufficient, loggingConsistency: .unknown,
        dataState: .empty, comparison: nil, evidence: .empty)
}
