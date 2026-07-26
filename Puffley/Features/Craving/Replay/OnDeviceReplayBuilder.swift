import Foundation

/// The deterministic replay engine (craving-replay contract §4). It owns EVERY
/// app-recorded event (context/craving-marker/intervention/outcome), all timestamps,
/// the sufficiency decision, and the earliest-supported-context earlier point (P-R1).
///
/// It is the always-available offline fallback AND the assembler that merges Claude's
/// lead-up events onto the engine's skeleton. Claude never touches this truth.
public enum OnDeviceReplayBuilder {

    /// Minimum substantive events (excluding the bare "craving started" marker) for a
    /// replay to be worth showing (contract §4 sufficiency).
    static let minSubstantiveEvents = 2

    // MARK: - App-recorded skeleton (the engine's truth)

    /// The ordered app-recorded events for a craving, from structured fields ONLY —
    /// no raw text, no thought/feeling. Order is assigned by the assembler.
    public static func appRecordedEvents(for craving: Craving, tinyActions: [TinyAction]) -> [CravingReplayEvent] {
        var out: [CravingReplayEvent] = []

        if let trigger = craving.triggerCategory {
            out.append(CravingReplayEvent(
                order: 0, source: .appRecorded, kind: .context,
                text: ReplayCopy.contextSentence(for: trigger),
                timestamp: nil, confidence: .high, supportingInputIDs: ["trigger"]))
        }

        // The craving-start marker. Its exact time is NOT known — deliberately no
        // timestamp (that uncertainty is the whole point of the feature).
        out.append(CravingReplayEvent(
            order: 0, source: .appRecorded, kind: .craving,
            text: ReplayCopy.cravingStartedSentence,
            timestamp: nil, confidence: .high, supportingInputIDs: ["timestamp"]))

        if let used = craving.usedKind {
            out.append(CravingReplayEvent(
                order: 0, source: .appRecorded, kind: .intervention,
                text: ReplayCopy.interventionSentence(for: used, tinyActions: tinyActions),
                timestamp: craving.startedAt, confidence: .high,
                supportingInputIDs: ["interventionUsed", "timestamp"]))
        }

        if let outcome = craving.outcome {
            out.append(CravingReplayEvent(
                order: 0, source: .appRecorded, kind: .outcome,
                text: ReplayCopy.outcomeSentence(for: outcome),
                timestamp: craving.endedAt, confidence: .high, supportingInputIDs: ["outcome"]))
        }
        return out
    }

    // MARK: - Earlier point & observation (deterministic)

    public static func earlierPoint(for craving: Craving, calendar: Calendar = .current) -> ReplayEarlierPoint? {
        if let trigger = craving.triggerCategory {
            return ReplayEarlierPoint(label: ReplayCopy.earlierPointLabel(for: trigger),
                                      reason: ReplayCopy.earlierPointContextReason)
        }
        // No context, but a known time → a gentle "a little earlier".
        let timeLabel = ReplayCopy.timeLabel(for: craving.startedAt, calendar: calendar)
        return ReplayEarlierPoint(label: ReplayCopy.earlierPointTimeLabel,
                                  reason: ReplayCopy.earlierPointTimeReason(timeLabel: timeLabel))
    }

    // MARK: - Assembly (merge lead-up + skeleton)

    /// Merge Claude's lead-up events (contract §3 order) onto the engine skeleton and
    /// renumber. Lead-up first (the build-up), then context/craving marker, then
    /// intervention, then outcome — mirroring the reconstructed sequence. Computes
    /// `isSufficient`. Used for BOTH the deterministic-only replay (empty `leadUp`)
    /// and the Claude-augmented one.
    public static func assemble(leadUp: [CravingReplayEvent], for craving: Craving,
                                tinyActions: [TinyAction], observation: String?,
                                earlierPoint: ReplayEarlierPoint?, source: TriggerSource,
                                promptVersion: Int) -> CravingReplay {
        let skeleton = appRecordedEvents(for: craving, tinyActions: tinyActions)

        // Lead-up context/thought/feeling come first; then the skeleton's context (if
        // any) is redundant with a Claude context — but we keep the engine's context
        // as the authoritative one only when Claude supplied NO context event, to
        // avoid a duplicated "work-related" line.
        let claudeHasContext = leadUp.contains { $0.kind == .context }
        let orderedSkeleton = skeleton.filter { !(claudeHasContext && $0.kind == .context) }

        let merged = leadUp + orderedSkeleton
        let renumbered = merged.enumerated().map { $0.element.reordered($0.offset) }

        // Substantive = everything except the bare craving-start marker.
        let substantive = renumbered.filter { $0.kind != .craving }.count
        let sufficient = substantive >= minSubstantiveEvents

        return CravingReplay(events: sufficient ? renumbered : [],
                             observation: sufficient ? observation : nil,
                             earlierPoint: sufficient ? earlierPoint : nil,
                             isSufficient: sufficient, source: source, promptVersion: promptVersion)
    }

    /// The pure deterministic replay — structured fields only, no Claude, no raw text.
    /// The always-available offline path and the fail-closed fallback.
    public static func build(craving: Craving, tinyActions: [TinyAction] = [],
                             now: Date = Date(), calendar: Calendar = .current) -> CravingReplay {
        let hasContext = craving.triggerCategory != nil
        return assemble(leadUp: [], for: craving, tinyActions: tinyActions,
                        observation: ReplayCopy.deterministicObservation(hasContext: hasContext),
                        earlierPoint: earlierPoint(for: craving, calendar: calendar),
                        source: .onDevice, promptVersion: ReplayPromptVersion.current)
    }
}
