import Foundation
import os

/// Local-only record of what the safety layer did to a model response.
///
/// It exists because the old clinical denylist was rejecting legitimate copy and
/// nobody could tell: a rejection is invisible from the outside, since the app
/// simply shows its deterministic fallback and carries on. Without a count, "the
/// filter is too broad" stays an opinion.
///
/// **This never leaves the device.** Entries go to an in-memory ring buffer and to
/// `os.Logger`, which writes to the local system log. There is no upload, no
/// analytics call, and no persistence to disk. `matched` can contain a sentence a
/// model generated about this person, which is exactly why it stays local.
public enum ClaudeSafetyLog {

    public enum Outcome: String, Sendable {
        /// The response passed every check and was shown.
        case accepted
        /// A rule rejected it; the caller fell back to deterministic copy.
        case rejected
        /// The call never returned (offline, timeout, transport). Not a safety event.
        case unavailable
    }

    public struct Entry: Sendable, Equatable {
        public let at: Date
        /// Which surface asked — "understand", "moment", "replay", "patterns", "prepare".
        public let surface: String
        public let outcome: Outcome
        /// The rule that rejected it, when `outcome == .rejected`.
        public let ruleID: String?
        public let reason: String?
        /// The offending sentence, truncated. Local only.
        public let matched: String?
        /// Whether the caller then used its deterministic path.
        public let usedFallback: Bool
    }

    private static let logger = Logger(subsystem: "com.puffley.Puffley", category: "safety")
    private static let lock = NSLock()
    private static let capacity = 100
    nonisolated(unsafe) private static var buffer: [Entry] = []

    public static func record(surface: String,
                              outcome: Outcome,
                              violation: ProhibitedLanguage.Violation? = nil,
                              usedFallback: Bool) {
        // The rejected sentence IS the prohibited advice. Keeping it in a readable
        // buffer means the thing the filter exists to suppress is retained in the
        // process, and `entries()` is public. Kept in DEBUG, where it is the whole
        // point of the log; dropped entirely in Release, where the rule id and the
        // count are what answer "is this rule too broad".
        #if DEBUG
        let retained = violation?.matched
        #else
        let retained: String? = nil
        #endif
        let entry = Entry(at: Date(), surface: surface, outcome: outcome,
                          ruleID: violation?.ruleID, reason: violation?.reason,
                          matched: retained, usedFallback: usedFallback)
        lock.lock()
        buffer.append(entry)
        if buffer.count > capacity { buffer.removeFirst(buffer.count - capacity) }
        lock.unlock()

        switch outcome {
        case .rejected:
            // `.private` on the generated text: it is about this person and must not
            // appear in a sysdiagnose shared with anyone.
            logger.warning("""
                safety: rejected \(surface, privacy: .public) \
                rule=\(violation?.ruleID ?? "unknown", privacy: .public) \
                fallback=\(usedFallback, privacy: .public) \
                text=\(retained ?? "", privacy: .private)
                """)
        case .accepted:
            logger.debug("safety: accepted \(surface, privacy: .public)")
        case .unavailable:
            logger.debug("safety: unavailable \(surface, privacy: .public) fallback=\(usedFallback, privacy: .public)")
        }
    }

    /// Newest last. For the debug inspector and tests.
    public static func entries() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }

    /// How many rejections each rule caused this session — the number that tells
    /// you whether a rule is too broad.
    public static func rejectionCountsByRule() -> [String: Int] {
        entries().reduce(into: [:]) { counts, e in
            guard e.outcome == .rejected, let id = e.ruleID else { return }
            counts[id, default: 0] += 1
        }
    }

    public static func reset() {
        lock.lock(); buffer.removeAll(); lock.unlock()
    }
}
