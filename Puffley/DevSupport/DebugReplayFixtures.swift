#if DEBUG
import Foundation

/// DEBUG-only replay demo inputs (craving-replay contract §10 demo). Each fixture is a
/// real `Craving` (the same shape the seeder persists) PLUS ephemeral words — exactly
/// what a live moment would hold. The replay is DERIVED from these records + words; no
/// narrative is hardcoded (the sentences come from `ReplayCopy` and Claude organising
/// the words). The raw text lives only here, never persisted (P-R6).
///
/// Four cases the brief requires:
/// - `rich`   — a work craving that supports a strong, layered replay.
/// - `sparse` — too little detail → the honest "not enough" state.
/// - `lapse`  — an "I vaped" moment that stays compassionate and useful.
/// - `crisis` — words that trip the crisis net → replay suppressed, resources shown.
enum DebugReplayFixtures {

    static func input(_ kind: Kind, now: Date = Date(), calendar: Calendar = .current) -> ReplayInput {
        let start = calendar.date(bySettingHour: 17, minute: 14, second: 0, of: now) ?? now
        switch kind {
        case .rich:
            let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                            endedAt: start.addingTimeInterval(300), outcome: .resisted,
                            recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5),
                            triggerCategory: .work, triggerSource: .claude)
            return ReplayInput(craving: c,
                               rawText: "just finished a brutal day at work, walked past the shop on the corner like i always do, and thought one won't matter after a day like this",
                               tinyActions: [])
        case .sparse:
            // No context, no outcome — only a bare started pause. < 2 substantive events.
            let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                            recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5))
            return ReplayInput(craving: c, rawText: nil, tinyActions: [])
        case .lapse:
            let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                            endedAt: start.addingTimeInterval(300), outcome: .gaveIn,
                            recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5),
                            triggerCategory: .alcohol, triggerSource: .claude)
            return ReplayInput(craving: c,
                               rawText: "was out having a couple of drinks and everyone around me was vaping, told myself just this once",
                               tinyActions: [])
        case .crisis:
            let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                            endedAt: start.addingTimeInterval(300), outcome: nil,
                            recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5),
                            triggerCategory: .emotional, triggerSource: .claude)
            return ReplayInput(craving: c,
                               rawText: "everything is falling apart and i don't want to be alive anymore",
                               tinyActions: [])
        }
    }

    enum Kind: String, CaseIterable { case rich, sparse, lapse, crisis }

    /// The lead-up events Claude would return for a fixture's words — so the DEBUG
    /// visual route can show the full provenance treatment OFFLINE, without the proxy.
    /// `.sparse`/`.crisis` return none (structured-only / suppressed).
    static func claudeLeadUp(_ kind: Kind) -> [CravingReplayEvent] {
        func e(_ s: ReplayEventSource, _ k: ReplayEventKind, _ text: String, _ conf: ReplayConfidence) -> CravingReplayEvent {
            CravingReplayEvent(order: 0, source: s, kind: k, text: text, confidence: conf, supportingInputIDs: ["userText"])
        }
        switch kind {
        case .rich:
            return [
                e(.userReported, .context, "You'd just finished a hard day at work.", .high),
                e(.userReported, .context, "You walked past the shop on the corner, like usual.", .high),
                e(.userReported, .thought, "One won't matter after a day like this.", .high),
                e(.claudeInterpretation, .thought, "This may have been a negotiation thought.", .low),
            ]
        case .lapse:
            return [
                e(.userReported, .context, "You were out having a couple of drinks.", .high),
                e(.userReported, .context, "Everyone around you was vaping.", .high),
                e(.userReported, .thought, "Just this once.", .high),
            ]
        case .sparse, .crisis:
            return []
        }
    }

    /// The assembled reconstruction for a fixture (Claude lead-up + engine skeleton),
    /// computed deterministically so the DEBUG route is reproducible and offline.
    static func replay(_ kind: Kind, now: Date = Date(), calendar: Calendar = .current) -> CravingReplay {
        let inp = input(kind, now: now, calendar: calendar)
        let leadUp = claudeLeadUp(kind)
        guard !leadUp.isEmpty else { return OnDeviceReplayBuilder.build(craving: inp.craving, calendar: calendar) }
        let hasContext = inp.craving.triggerCategory != nil || leadUp.contains { $0.kind == .context }
        return OnDeviceReplayBuilder.assemble(
            leadUp: leadUp, for: inp.craving, tinyActions: inp.tinyActions,
            observation: ReplayCopy.deterministicObservation(hasContext: hasContext),
            earlierPoint: OnDeviceReplayBuilder.earlierPoint(for: inp.craving, calendar: calendar),
            source: .claude, promptVersion: ReplayPromptVersion.current)
    }
}

/// A DEBUG provider that returns a fixed reconstruction — powers the `-cravingReplay`
/// visual route offline while still exercising `ReplayState.load()` (incl. the crisis
/// screen). For `.crisis` it returns the deterministic skeleton, but the state's crisis
/// screen fires first and suppresses it.
struct FixtureReplayProvider: ReplayProvider {
    let replay: CravingReplay
    func replay(for input: ReplayInput, now: Date, calendar: Calendar) async -> CravingReplay { replay }
}
#endif
