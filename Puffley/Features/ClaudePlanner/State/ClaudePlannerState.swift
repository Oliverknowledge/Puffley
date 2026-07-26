import Foundation

/// Whether the plan on screen came from the live proxy or the deterministic
/// fixture (claude-planner-api-contract §11). Drives the subtle "example" marker
/// in the result view; the fixture is used as a *plan source* only in explicit
/// demo mode — never as a silent substitute on a live failure (§8).
public enum PlanSource: Sendable { case live, fixture }

/// Drives the "Prepare with Claude" planner surface (claude-planner-api-contract
/// §7–§9). It owns the focused Consent → Loading → Result / Fallback state
/// machine over a *frozen* domain: it builds the privacy-preserving
/// `PreparationEvidencePacket` from an already-derived `RecoveryInsight`, asks a
/// `ClaudePlannerClient` for a validated plan, and exposes editable copies of the
/// plan's executable fields — all constrained to what the packet allows.
///
/// Honesty & consent invariants (contract §7, §8):
/// - Claude features stay OFF until the user explicitly consents; nothing is sent
///   before `grantConsent()`.
/// - On ANY `ClaudePlannerError` (or a packet that could not be built) the surface
///   falls back to a calm, deterministic message — it NEVER shows a fabricated
///   plan. The fixture response appears only when `source == .fixture`, i.e. an
///   explicit offline demo.
/// - Editing can only pick values the packet already offers (`ClaudeActionCatalog`
///   ids, the packet's delay options); it never invents a statistic or an action.
/// - A response that arrives after the user dismissed or re-requested is dropped
///   (request-token stale suppression), so a slow reply can't overwrite the UI.
@MainActor
@Observable
public final class ClaudePlannerState {

    /// The focused planner's mutually exclusive phases (contract §9).
    public enum Phase: Equatable {
        /// No qualifying evidence — the packet could not be built. The caller
        /// won't offer the entry, but the surface stays safe if presented.
        case unavailable
        /// Consent not yet granted; the disclosure sheet is shown.
        case needsConsent
        /// A request is in flight.
        case loading
        /// A validated plan is on screen (see `response` + the edited fields).
        case result
        /// The deterministic fallback offer (contract §8).
        case fallback
    }

    /// The calm, deterministic copy shown on any failure (contract §8). Never a
    /// fabricated Claude plan.
    public static let fallbackMessage =
        "Puffley couldn't build the personalised explanation right now. "
        + "You can still prepare a 5-minute delay for your usual window."

    /// The preparation offsets (minutes before the window) the user may pick from.
    /// A UI preference, not a derived statistic — editing the offset only changes
    /// how early the reminder fires.
    public static let offsetOptions = [5, 10, 15, 20, 30]

    // MARK: Injected dependencies

    private var preferences: ClaudePreferences
    private let client: ClaudePlannerClient
    private let cache: ClaudePlanCache
    private let defaultDelay: DelayDuration

    /// The plan source marker (contract §11). `.fixture` shows the subtle
    /// "example" marker; it is set by the caller for explicit demo mode.
    public let source: PlanSource

    /// The raw evidence behind the insight, surfaced so the result view can open
    /// the shared "How this was calculated" sheet (contract §9 "view evidence").
    public let insightEvidence: InsightEvidence

    // MARK: Observed state

    /// The current phase of the planner.
    public private(set) var phase: Phase

    /// The privacy-preserving packet sent to the proxy, built once from the
    /// injected insight (contract §1). `nil` ⇒ `.unavailable`.
    public private(set) var packet: PreparationEvidencePacket?

    /// The last validated response. `nil` until a plan arrives.
    public private(set) var response: ClaudePreparationResponse?

    /// Whether the user has already spent their single regenerate (contract §9).
    public private(set) var hasRegenerated = false

    /// Whether the currently edited plan has been saved to the cache.
    public private(set) var isSaved = false

    // MARK: Editable plan (all constrained to the packet)

    /// Chosen delay length in minutes — always one of the packet's delay options.
    public private(set) var editedDelayMinutes: Int
    /// Chosen preparation offset in minutes — always one of `offsetOptions`.
    public private(set) var editedOffsetMinutes: Int
    /// Chosen replacement action id — always in `ClaudeActionCatalog.replacement`.
    public private(set) var editedReplacementActionID: String
    /// Chosen environmental action id — `nil` or a catalog id; never invented.
    public private(set) var editedEnvironmentalActionID: String?
    /// The coping statement the user can freely reword (their own words).
    public var editedCopingStatement: String

    // MARK: Stale suppression

    /// Bumped on every request and on dismiss; a reply whose token no longer
    /// matches is ignored (contract §8 mid-request departure).
    private var requestToken = 0

    // MARK: Init

    public init(insight: RecoveryInsight,
                defaultDelay: DelayDuration,
                client: ClaudePlannerClient,
                preferences: ClaudePreferences,
                cache: ClaudePlanCache,
                source: PlanSource,
                delayOptions: [DelayDuration] = DelayDuration.allCases) {
        self.preferences = preferences
        self.client = client
        self.cache = cache
        self.defaultDelay = defaultDelay
        self.source = source
        self.insightEvidence = insight.evidence

        let builtPacket = PreparationEvidenceBuilder.packet(
            from: insight, delayOptions: delayOptions, defaultDelay: defaultDelay)
        self.packet = builtPacket

        // Seed the editable fields from the packet's own defaults, so they are
        // valid even before any plan arrives.
        self.editedDelayMinutes = builtPacket?.selectedDefaultDelayMinutes ?? defaultDelay.minutes
        self.editedOffsetMinutes = 10
        self.editedReplacementActionID = builtPacket?.allowedReplacementActions.first?.id ?? ""
        self.editedEnvironmentalActionID = nil
        self.editedCopingStatement = ""

        self.phase = builtPacket == nil ? .unavailable : .needsConsent
    }

    // MARK: Derived helpers for the view

    /// Whether the current source is the explicit demo fixture (contract §11).
    public var isFixture: Bool { source == .fixture }

    /// The delay presets the picker offers, mapped back from the packet's option
    /// minutes to the shared `DelayDuration` cases (contract §9 "an existing
    /// delay preset").
    public var delayDurationOptions: [DelayDuration] {
        (packet?.currentDelayOptionsMinutes ?? []).compactMap(DelayDuration.init(rawValue:))
    }

    /// The replacement actions the plan may choose from (`ClaudeActionCatalog`).
    public var replacementOptions: [AllowedAction] { packet?.allowedReplacementActions ?? [] }

    /// The optional environmental actions the plan may choose from.
    public var environmentalOptions: [AllowedAction] { packet?.allowedEnvironmentalActions ?? [] }

    /// The descriptive prepared-vs-unprepared figures, if the packet carried them
    /// (contract §1). Rendered only alongside the "observation, not proof" line.
    public var preparednessComparison: PreparednessFacts? { packet?.preparednessComparison }

    /// Whether the single regenerate is still available (contract §9).
    public var canRegenerate: Bool { !hasRegenerated && packet != nil }

    /// The plan reflecting the user's edits, ready to save (contract §9 "save
    /// plan"). `nil` until a response exists.
    public var currentEditedResponse: ClaudePreparationResponse? {
        guard let r = response else { return nil }
        return ClaudePreparationResponse(
            schemaVersion: r.schemaVersion,
            patternSummary: r.patternSummary,
            planSummary: r.planSummary,
            suggestedPreparationOffsetMinutes: editedOffsetMinutes,
            suggestedDelayMinutes: editedDelayMinutes,
            replacementActionID: editedReplacementActionID,
            environmentalActionID: editedEnvironmentalActionID,
            copingStatement: editedCopingStatement,
            evidenceReferences: r.evidenceReferences,
            limitations: r.limitations)
    }

    // MARK: Consent

    /// Accept the disclosure (contract §7): enable Claude features, then request.
    public func grantConsent() {
        preferences.claudeEnabled = true
        requestPlan()
    }

    /// Decline the disclosure. Non-punitive and inert — changes nothing, sends
    /// nothing (contract §7).
    public func declineConsent() {}

    // MARK: Request

    /// Request a plan for the current packet. Gates on consent (else
    /// `.needsConsent`); a missing packet resolves to `.unavailable`.
    public func requestPlan() {
        guard let packet else { phase = .unavailable; return }
        guard preferences.claudeEnabled else { phase = .needsConsent; return }
        startRequest(packet: packet)
    }

    /// Spend the single regenerate, reusing the SAME packet (contract §9). If the
    /// insight changed the caller builds a fresh state, so the packet is stable.
    public func regenerate() {
        guard canRegenerate, let packet else { return }
        // Regenerate is still a request: it must honour consent exactly like
        // requestPlan (contract §7 — nothing is sent before consent).
        guard preferences.claudeEnabled else { phase = .needsConsent; return }
        hasRegenerated = true
        startRequest(packet: packet)
    }

    private func startRequest(packet: PreparationEvidencePacket) {
        requestToken &+= 1
        let token = requestToken
        phase = .loading
        isSaved = false
        let client = self.client
        Task { @MainActor in
            do {
                let response = try await client.plan(for: packet)
                guard token == self.requestToken else { return }   // stale / dismissed
                // Belt-and-braces: re-validate against the exact packet before
                // trusting ANY client (contract §3 defence in depth). A future or
                // stubbed non-validating client can never surface an unsafe plan —
                // the state itself fails closed.
                switch ClaudeResponseValidator.validate(response, against: packet) {
                case .success(let valid): self.apply(valid)
                case .failure: self.phase = .fallback
                }
            } catch {
                guard token == self.requestToken else { return }   // stale / dismissed
                self.phase = .fallback                              // never a fake plan
            }
        }
    }

    /// Invalidate any in-flight request so a late reply cannot apply (contract §8).
    /// The presenter handles the actual dismissal.
    public func dismiss() {
        requestToken &+= 1
    }

    private func apply(_ response: ClaudePreparationResponse) {
        self.response = response
        if let packet {
            editedDelayMinutes = packet.currentDelayOptionsMinutes.contains(response.suggestedDelayMinutes)
                ? response.suggestedDelayMinutes
                : packet.selectedDefaultDelayMinutes
            editedReplacementActionID = packet.allowedReplacementActions.contains { $0.id == response.replacementActionID }
                ? response.replacementActionID
                : (packet.allowedReplacementActions.first?.id ?? response.replacementActionID)
            if let env = response.environmentalActionID,
               packet.allowedEnvironmentalActions.contains(where: { $0.id == env }) {
                editedEnvironmentalActionID = env
            } else {
                editedEnvironmentalActionID = nil
            }
        } else {
            editedDelayMinutes = response.suggestedDelayMinutes
            editedReplacementActionID = response.replacementActionID
            editedEnvironmentalActionID = response.environmentalActionID
        }
        editedOffsetMinutes = response.suggestedPreparationOffsetMinutes
        editedCopingStatement = response.copingStatement
        isSaved = false
        phase = .result
    }

    // MARK: Edit (constrained — editing never invents values)

    /// Pick a delay length. Ignored unless it is one of the packet's options.
    public func setDelayMinutes(_ minutes: Int) {
        guard packet?.currentDelayOptionsMinutes.contains(minutes) == true else { return }
        editedDelayMinutes = minutes
    }

    /// Pick a preparation offset. Ignored unless it is one of `offsetOptions`.
    public func setOffsetMinutes(_ minutes: Int) {
        guard Self.offsetOptions.contains(minutes) else { return }
        editedOffsetMinutes = minutes
    }

    /// Pick a replacement action. Ignored unless it is a catalog id in the packet.
    public func setReplacementActionID(_ id: String) {
        guard replacementOptions.contains(where: { $0.id == id }) else { return }
        editedReplacementActionID = id
    }

    /// Pick (or clear, with `nil`) an environmental action. A non-nil id is
    /// ignored unless it is a catalog id in the packet.
    public func setEnvironmentalActionID(_ id: String?) {
        if let id {
            guard environmentalOptions.contains(where: { $0.id == id }) else { return }
        }
        editedEnvironmentalActionID = id
    }

    // MARK: Save

    /// Save the edited plan to the local cache (contract §7, §9). Stores the
    /// already-validated response DTO with the user's edits applied.
    public func savePlan() {
        guard let edited = currentEditedResponse else { return }
        cache.save(edited)
        isSaved = true
    }
}

#if DEBUG
public extension ClaudePlannerState {

    /// The visual scenarios exercised by `#Preview`s and DEBUG validation.
    enum PreviewScenario {
        case needsConsent
        case loading
        case resultEstablished
        case resultWithComparison
        case fallback
        case saved
        case fixtureMarked
        case minimalUnavailable
    }

    /// No-persistence factory: builds an in-memory-backed state and forces the
    /// requested phase so every scenario renders deterministically without a
    /// live client.
    static func preview(_ scenario: PreviewScenario) -> ClaudePlannerState {
        let insight: RecoveryInsight = {
            switch scenario {
            case .minimalUnavailable: return .empty
            case .resultWithComparison: return previewInsight(withComparison: true)
            default: return previewInsight(withComparison: false)
            }
        }()

        let source: PlanSource = scenario == .fixtureMarked ? .fixture : .live
        let state = ClaudePlannerState(
            insight: insight,
            defaultDelay: .five,
            client: FixtureClaudePlannerClient(),
            preferences: InMemoryClaudePreferences(claudeEnabled: scenario != .needsConsent),
            cache: InMemoryClaudePlanCache(),
            source: source)

        switch scenario {
        case .needsConsent:
            state.phase = .needsConsent
        case .loading:
            state.phase = .loading
        case .minimalUnavailable:
            state.phase = .unavailable
        case .fallback:
            state.phase = .fallback
        case .resultEstablished, .resultWithComparison, .fixtureMarked:
            if let packet = state.packet {
                state.apply(ClaudePreparationFixture.response(for: packet))
            }
        case .saved:
            if let packet = state.packet {
                state.apply(ClaudePreparationFixture.response(for: packet))
                state.savePlan()
            }
        }
        return state
    }

    private static func previewInsight(withComparison: Bool) -> RecoveryInsight {
        RecoveryInsight(
            riskWindow: RiskWindow(startHour: 16, endHour: 18, eventCount: 23, distinctDays: 9, runnerUpCount: 9),
            confidence: .established,
            loggingConsistency: .stable,
            dataState: .sufficient,
            comparison: withComparison
                ? PreparednessComparison(preparedResisted: 6, preparedTotal: 8,
                                         unpreparedResisted: 9, unpreparedTotal: 20)
                : nil,
            evidence: InsightEvidence(totalEvents: 51, observationSpanDays: 21, loggedDays: 15,
                                      bucketCounts: [0, 0, 0, 0, 1, 2, 4, 9, 23, 7, 4, 1], bucketHours: 2))
    }
}
#endif
