import Foundation

/// "Get a short human overview of these approved findings." The deterministic
/// conformance returns `PersonalPatternsCopy.overview` (the fail-closed fallback);
/// the Claude conformance (added by the orchestrator) calls `/v1/patterns` and
/// re-validates, falling back to deterministic on any failure.
public protocol PatternsSynthesisProvider: Sendable {
    func overview(for report: PersonalPatternsReport) async -> String
}

/// The always-available, offline synthesis — the engine's own findings, worded
/// deterministically. Never sends anything anywhere.
public struct DeterministicPatternsSynthesis: PatternsSynthesisProvider {
    public init() {}
    public func overview(for report: PersonalPatternsReport) async -> String {
        PersonalPatternsCopy.overview(report)
    }
}

/// Drives the "Your patterns" screen (personal-patterns contract §8). Computes the
/// deterministic report from the craving history and asks the synthesis provider
/// for a one-paragraph overview (Claude when consented, else deterministic). Pure
/// read model — it never mutates a store.
@MainActor
@Observable
public final class PersonalPatternsState {
    private let cravingStore: CravingStore
    private let clock: () -> Date
    private let calendar: Calendar
    private let config: PersonalPatternsConfig
    private let synthesis: PatternsSynthesisProvider

    public private(set) var report: PersonalPatternsReport = .empty
    public private(set) var overview: String = ""
    public private(set) var isLoadingOverview = false

    public init(cravingStore: CravingStore,
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current,
                config: PersonalPatternsConfig = .default,
                synthesis: PatternsSynthesisProvider = DeterministicPatternsSynthesis()) {
        self.cravingStore = cravingStore
        self.clock = clock
        self.calendar = calendar
        self.config = config
        self.synthesis = synthesis
    }

    /// Recompute the report from current history and refresh the overview.
    public func load() {
        let cravings = (try? cravingStore.all()) ?? []
        report = PersonalPatternsEngine.report(cravings: cravings, now: clock(),
                                               calendar: calendar, config: config)
        isLoadingOverview = true
        let report = self.report
        let synthesis = self.synthesis
        Task {
            let text = await synthesis.overview(for: report)
            self.overview = text
            self.isLoadingOverview = false
        }
    }

    // MARK: - Previews

    /// A state parked with a fixed report + overview, for SwiftUI previews / debug
    /// routes — no store, no async, no persistence.
    public static func preview(_ report: PersonalPatternsReport,
                               overview: String) -> PersonalPatternsState {
        let state = PersonalPatternsState(cravingStore: InMemoryCravingStore())
        state.report = report
        state.overview = overview
        return state
    }
}
