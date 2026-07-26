import Foundation

/// Turning an approved draft into the plan the patient app receives.
///
/// **This is the authority boundary, and it runs exactly once — after the clinician
/// approves.** Before this function, everything is a proposal held in a draft. After
/// it, there is a `ContinuityPlan`: the same v1 document the patient app already
/// decodes, validates and honours, with no new field and no new privilege. The
/// clinician tool cannot teach the patient app anything it did not already
/// understand, which is why the receiving half needed no change to accept plans from
/// this feature.
///
/// **The draft loses things here, deliberately.** Evidence, per-item confidence, the
/// edited flag, removed items and the AI's uncertainty notes are all review
/// apparatus. They existed so a human could decide; the decision is now made, and
/// carrying them to the patient would present the AI's workings as part of the
/// clinician's instruction. The one thing that survives is `source` — the verbatim
/// words behind each item — because the patient app shows those, and a patient
/// checking a plan against what they remember hearing is the same act of verification
/// the clinician just performed.
public enum ContinuityPlanRendering {

    /// Why a draft could not be rendered. Distinct from a validation failure: these
    /// are things the clinician can fix on the review screen, so they are phrased as
    /// instructions to them rather than as errors.
    public enum RenderError: Error, Equatable {
        case noGoal
        case noClinicianName
        /// The rendered document failed the patient app's own decoder. Should be
        /// unreachable — the renderer respects every schema limit — so it carries the
        /// underlying reason rather than being swallowed.
        case rejectedBySchema(ContinuityPlanError)

        public var message: String {
            switch self {
            case .noGoal:
                return "Add a goal before approving — a plan needs something to aim for."
            case .noClinicianName:
                return "Add your name before approving. The patient sees who the plan came from."
            case .rejectedBySchema(let error):
                return "This plan couldn't be issued: \(error.diagnostic)"
            }
        }
    }

    /// The approved plan.
    ///
    /// - Parameters:
    ///   - draft: an approved draft. Removed and empty items are already excluded here.
    ///   - planId: the plan's identity, so a re-issue replaces rather than duplicates.
    ///   - issuedAt: when the clinician approved it.
    ///
    /// The result is **round-tripped through `ContinuityPlanDecoder` before it is
    /// returned.** The renderer respects every documented limit, so this should never
    /// fail — which is exactly why it is worth doing: if it ever does, a clinician
    /// finds out while the patient is still in the room, rather than the patient
    /// finding out when a QR code will not scan.
    public static func render(_ draft: ConsultationDraft,
                              planId: String = UUID().uuidString,
                              issuedAt: Date = Date()) throws -> ContinuityPlan {
        let goalText = draft.goal.text.trimmed
        guard draft.goal.isIncluded, !goalText.isEmpty else { throw RenderError.noGoal }
        let clinicianName = draft.clinicianDisplayName.trimmed
        guard !clinicianName.isEmpty else { throw RenderError.noClinicianName }

        let plan = ContinuityPlan(
            // **Only claim v2 when the plan actually uses v2.** A taper-less plan is
            // byte-identical to the v1 shape, so stamping every plan v2 would make a
            // clinician on a new build unable to hand anything to a patient on an
            // older one — refused for a field it does not carry. A plan announces the
            // newer contract only when it relies on newer meaning.
            schemaVersion: draft.taper == nil ? 1 : 2,
            planId: planId,
            issuedAt: issuedAt,
            clinician: .init(displayName: clip(clinicianName, 60)),
            patientFirstName: clip(draft.patientFirstName.trimmed, 60),
            goal: sourced(draft.goal),
            // Schema caps: 4 triggers, 4 interventions, 6 prohibitions, 3 escalations.
            // Applied by taking the first N rather than by refusing, because the
            // review screen already enforces the caps as the clinician edits — this
            // is the belt to that pair of braces, not the primary control.
            triggers: draft.triggers.filter(\.isIncluded).prefix(4).map(sourced),
            allowedInterventions: draft.interventions
                .filter { $0.item.isIncluded }
                .prefix(4)
                .map { ContinuityPlan.Intervention(text: clip($0.item.text.trimmed, 90),
                                                   source: clip(source(for: $0.item), 400),
                                                   kind: $0.kind) },
            prohibitedTopics: prohibitions(draft),
            escalationRules: draft.escalations
                .filter { $0.item.isIncluded }
                .prefix(3)
                .map { ContinuityPlan.EscalationRule(condition: clip($0.item.text.trimmed, 120),
                                                     action: $0.action,
                                                     source: clip(source(for: $0.item), 400)) },
            reviewDate: draft.reviewDate,
            patientSummary: draft.patientSummary?.trimmedNonEmpty.map { clip($0, 320) },
            confidence: .init(overall: level(draft.overallConfidence),
                              uncertain: Array(draft.uncertainties.prefix(4).map { clip($0, 120) })),
            // Passed through as-is. Unlike the text fields there is nothing to clip: a
            // count is already an `Int` and its quote was clipped when the draft was
            // built. The decoder gate below re-checks the range and the grounding, so a
            // taper the patient app would refuse never leaves the room.
            taper: draft.taper
        )

        // The patient app's own gate, run here so a bad document never leaves the room.
        do {
            try ContinuityPlanDecoder.validate(plan)
        } catch let error as ContinuityPlanError {
            throw RenderError.rejectedBySchema(error)
        }
        return plan
    }

    /// The scannable code, ready for a QR. Encoding is the existing transport's job —
    /// this feature adds no second way for a plan to travel.
    public static func code(for plan: ContinuityPlan) throws -> String {
        ContinuityPlanCode.makeCode(json: try encode(plan))
    }

    static func encode(_ plan: ContinuityPlan) throws -> Data {
        try JSONEncoder().encode(plan)
    }

    // MARK: - Items

    private static func sourced(_ item: ConsultationDraft.DraftItem) -> ContinuityPlan.SourcedText {
        ContinuityPlan.SourcedText(text: clip(item.text.trimmed, 90), source: clip(source(for: item), 400))
    }

    /// The verbatim words behind an item.
    ///
    /// **What a clinician-authored item quotes is the clinician.** The schema requires
    /// a non-empty `source` on every item, and an item the clinician typed has no
    /// transcript quote to give. Fabricating one would be the precise lie this
    /// feature is built to prevent, so the source says plainly that the clinician
    /// wrote it. The patient then sees "Added by your clinician" rather than a
    /// quotation that was never spoken.
    ///
    /// An *edited* item keeps its original quote: the clinician changed the wording of
    /// something that was genuinely said, and the words behind it are still real.
    private static func source(for item: ConsultationDraft.DraftItem) -> String {
        if let quote = item.evidence.first?.quote.trimmed, !quote.isEmpty, !item.isClinicianAuthored {
            return quote
        }
        return Copy.clinicianAuthoredSource
    }

    /// The prohibitions, with `medication` guaranteed present.
    ///
    /// The app enforces `medication` with or without a plan
    /// (`ContinuityAuthority.alwaysProhibited`), so omitting it here would not weaken
    /// anything. It is written in anyway so the patient's copy of the plan *says* so:
    /// a patient reading their plan should see the medication boundary listed as part
    /// of it, not discover it only when they ask a question.
    private static func prohibitions(_ draft: ConsultationDraft) -> [ContinuityPlan.Prohibition] {
        var rendered = draft.prohibitions
            .filter { $0.item.isIncluded }
            .map { ContinuityPlan.Prohibition(topic: $0.topic, source: clip(source(for: $0.item), 400)) }

        if !rendered.contains(where: { $0.topic == .medication }) {
            rendered.insert(.init(topic: .medication, source: Copy.alwaysMedicationSource), at: 0)
        }
        return Array(rendered.prefix(6))
    }

    private static func level(_ confidence: ConsultationDraft.Confidence) -> ContinuityPlan.Confidence.Level {
        switch confidence {
        case .low:    return .low
        case .medium: return .medium
        case .high:   return .high
        }
    }

    /// Truncation is a last resort, and it is why the review screen enforces the same
    /// limits live: a clinician should never discover their wording was cut by
    /// reading it on the patient's phone. Cut on a word boundary where one is near
    /// the limit, so the result reads as a shortened sentence rather than a severed one.
    static func clip(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = String(text.prefix(limit))
        guard let space = cut.lastIndex(of: " "), cut.distance(from: space, to: cut.endIndex) < 16 else {
            return cut.trimmed
        }
        return String(cut[..<space]).trimmed
    }

    enum Copy {
        static let clinicianAuthoredSource = "Added by your clinician during the review."
        static let alwaysMedicationSource = "Puffley never advises on medication — this holds in every plan."
    }
}

