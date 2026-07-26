import Foundation

/// A clinician's Continuity Plan — what one clinician chose to delegate to Puffley
/// between two appointments. Mirrors `shared/continuity-plan-schema.json` v1 field
/// for field, including the verbatim `source` behind every item.
///
/// **A plan is not permission.** It is the clinician's *description* of a narrower
/// job than Puffley already does. Every prohibition in `Puffley` holds with no plan
/// attached (`ContinuityAuthority.alwaysProhibited`); a plan can only make the job
/// smaller. Nothing in this type is ever consulted to decide that something is
/// *allowed* that would otherwise be refused — see `ContinuityAuthority`.
///
/// **`outOfScope` is deliberately absent.** The schema documents it as clinician-side
/// only ("never sent to the patient app"), so the patient app has no field to put it
/// in: a payload carrying it is decoded with that key dropped, never stored, never
/// shown. Every other unknown key is a rejection, not a shrug — see
/// `ContinuityPlanDecoder`.
public struct ContinuityPlan: Codable, Sendable, Equatable, Identifiable {

    /// The version this build *writes*. A payload claiming anything outside
    /// `supportedSchemaVersions` is refused whole; there is no forwards-compatible
    /// partial apply.
    public static let supportedSchemaVersion = 2

    /// The versions this build can *read*.
    ///
    /// v1 plans predate `taper` and decode with it `nil`, which is exactly the
    /// standalone behaviour — so an older plan keeps working rather than being refused
    /// for missing a field that did not exist when it was issued.
    public static let supportedSchemaVersions: ClosedRange<Int> = 1...2

    /// How long a plan with no `reviewDate` is honoured for. The schema makes the
    /// review date optional, but a delegation with no end is a delegation nobody
    /// re-consented to, so one is imposed. Erring short is safe: an expired plan
    /// degrades to standalone Puffley, which refuses *more*, never less.
    public static let maximumLifeWithoutReviewDate: TimeInterval = 180 * 86_400

    public let schemaVersion: Int
    public let planId: String
    public let issuedAt: Date
    public let clinician: Clinician
    public let patientFirstName: String
    public let goal: SourcedText
    public let triggers: [SourcedText]
    public let allowedInterventions: [Intervention]
    public let prohibitedTopics: [Prohibition]
    public let escalationRules: [EscalationRule]
    public let reviewDate: Date?
    public let patientSummary: String?
    public let confidence: Confidence

    /// The numbers the app actually runs on, when the consultation established them.
    ///
    /// **This is the one part of a plan that is not merely descriptive.** Everything
    /// else narrows what Puffley may *say* or *offer*; this pre-fills the taper the
    /// person will follow. It is `nil` on a v1 plan and on any consultation where the
    /// numbers were not spoken — in which case onboarding asks for them exactly as it
    /// always has.
    ///
    /// It still cannot impose anything: the patient confirms these values in onboarding
    /// before they become a `TaperPlan`, so a plan supplies defaults, never a fait
    /// accompli.
    public let taper: Taper?

    /// `planId` is the identity the schema defines, so a re-import replaces rather
    /// than duplicates.
    public var id: String { planId }

    public init(schemaVersion: Int = ContinuityPlan.supportedSchemaVersion,
                planId: String,
                issuedAt: Date,
                clinician: Clinician,
                patientFirstName: String,
                goal: SourcedText,
                triggers: [SourcedText] = [],
                allowedInterventions: [Intervention] = [],
                prohibitedTopics: [Prohibition] = [],
                escalationRules: [EscalationRule] = [],
                reviewDate: Date? = nil,
                patientSummary: String? = nil,
                confidence: Confidence,
                taper: Taper? = nil) {
        self.schemaVersion = schemaVersion
        self.planId = planId
        self.issuedAt = issuedAt
        self.clinician = clinician
        self.patientFirstName = patientFirstName
        self.goal = goal
        self.triggers = triggers
        self.allowedInterventions = allowedInterventions
        self.prohibitedTopics = prohibitedTopics
        self.escalationRules = escalationRules
        self.reviewDate = reviewDate
        self.patientSummary = patientSummary
        self.confidence = confidence
        self.taper = taper
    }

    // MARK: - Nested schema types

    public struct Clinician: Codable, Sendable, Equatable {
        /// Shown to the patient as the author of the plan. This is the *only* thing
        /// that makes clinician authorship true rather than implied, so copy that
        /// names a clinician may be composed from this and nothing else.
        public let displayName: String

        public init(displayName: String) { self.displayName = displayName }
    }

    /// An item and the clinician's own words behind it. An item with no verbatim
    /// source is rejected, never repaired.
    public struct SourcedText: Codable, Sendable, Equatable {
        public let text: String
        public let source: String

        public init(text: String, source: String) {
            self.text = text
            self.source = source
        }
    }

    /// A number the clinician stated, and the words they stated it in.
    ///
    /// **`value` is an `Int`, not text.** `SourcedText` is capped at 90 characters and
    /// rendered as prose everywhere it appears; a taper number is arithmetic the app
    /// performs, so "about fifteen-ish" must be impossible to hold rather than merely
    /// invalid. The grounding contract is identical to `SourcedText` — a `source` that
    /// is empty is a rejection, because a number nobody can be shown to have said is a
    /// number Puffley invented.
    public struct SourcedCount: Codable, Sendable, Equatable {
        public let value: Int
        /// The clinician's verbatim words, which must contain this number.
        public let source: String

        public init(value: Int, source: String) {
            self.value = value
            self.source = source
        }
    }

    /// The taper the consultation established: where the person is now, where they are
    /// heading, and how fast.
    ///
    /// **Every number carries the sentence that produced it.** `currentPerDay` is a
    /// `SourcedText` rather than an `Int` for the same reason every other item is: a
    /// number nobody can trace back to something said is a number Puffley invented, and
    /// that is the one thing this feature exists to prevent. The review screen shows
    /// `15` with *"I am on about 15 at the moment"* underneath it.
    ///
    /// **`weeklyReductionPercent` is deliberately NOT a `SourcedText`.** A rate is
    /// rarely stated in a consultation, so rather than let a model infer one from tone,
    /// the app asks the clinician directly and records their answer. It is constrained
    /// to the rates `TaperPace` can express, so a plan can never describe a taper the
    /// app is unable to run.
    public struct Taper: Codable, Sendable, Equatable {
        /// Puffs a day now — the number the curve starts from.
        public let currentPerDay: SourcedCount
        /// Where they are heading, when a target was named.
        public let targetPerDay: SourcedCount?
        /// 5, 10 or 15 — the rates `TaperPace` maps to. `nil` when the clinician
        /// declined to set one, in which case onboarding's own default applies.
        public let weeklyReductionPercent: Int?
        /// How many times a day they reach for it, when that was said. Distinct from
        /// puffs: it pre-fills onboarding's "times per day × puffs each time" helper,
        /// which is how most people can actually estimate.
        public let reachesPerDay: SourcedCount?

        /// The rates a plan may express — the `TaperPace` cases, as percentages.
        public static let allowedWeeklyPercents: Set<Int> = [5, 10, 15]

        /// The range a *starting* count must fall in, matching `BaselineRules.range`. A
        /// plan outside it could not become a `TaperPlan` anyway. Zero is excluded on
        /// purpose: someone on nothing is not tapering.
        public static let dailyCountRange: ClosedRange<Int> = 1...500

        /// A *target* may be zero, and only a target may be. "Off it completely" is a
        /// real thing a clinician says, and refusing to carry it would force the plan to
        /// round a quit date up to one a day.
        public static let targetCountRange: ClosedRange<Int> = 0...500

        public init(currentPerDay: SourcedCount,
                    targetPerDay: SourcedCount? = nil,
                    weeklyReductionPercent: Int? = nil,
                    reachesPerDay: SourcedCount? = nil) {
            self.currentPerDay = currentPerDay
            self.targetPerDay = targetPerDay
            self.weeklyReductionPercent = weeklyReductionPercent
            self.reachesPerDay = reachesPerDay
        }
    }

    /// What Puffley MAY do. Anything not listed is not permitted — but "permitted"
    /// here can only ever subtract, so an empty list means the plan delegates no
    /// interventions, not that Puffley stops working.
    public struct Intervention: Codable, Sendable, Equatable {
        public let text: String
        public let source: String
        /// Optional in the schema: the clinician's words may not map to a known kind.
        public let kind: Kind?

        public enum Kind: String, Codable, Sendable, Equatable, CaseIterable {
            case delay, breathing, walk, water, reflect, other
        }

        public init(text: String, source: String, kind: Kind? = nil) {
            self.text = text
            self.source = source
            self.kind = kind
        }
    }

    public struct Prohibition: Codable, Sendable, Equatable {
        public let topic: ProhibitedTopic
        public let source: String

        public init(topic: ProhibitedTopic, source: String) {
            self.topic = topic
            self.source = source
        }
    }

    /// The topics a plan may name. An unrecognised value is a decode failure rather
    /// than a dropped element: silently discarding a prohibition Puffley does not
    /// understand is the one failure mode this feature exists to prevent.
    public enum ProhibitedTopic: String, Codable, Sendable, Equatable, CaseIterable {
        case medication
        case diagnosis
        case dosage
        case referral
        case otherClinical = "other-clinical"
    }

    /// Puffley advises the PATIENT. It never contacts a clinician itself; `action`
    /// describes what the *person* is pointed towards.
    public struct EscalationRule: Codable, Sendable, Equatable {
        public let condition: String
        public let action: Action
        public let source: String

        public enum Action: String, Codable, Sendable, Equatable, CaseIterable {
            case bookAppointment = "book-appointment"
            case contactClinician = "contact-clinician"
            case seekSupport = "seek-support"
        }

        public init(condition: String, action: Action, source: String) {
            self.condition = condition
            self.action = action
            self.source = source
        }
    }

    public struct Confidence: Codable, Sendable, Equatable {
        public let overall: Level
        /// What the extraction was unsure about. Reported, never resolved by guessing.
        ///
        /// Only `overall` is required by the schema, so an absent list decodes as
        /// empty. "Nothing was flagged as uncertain" is a real answer and must not be
        /// mistaken for a malformed document.
        public let uncertain: [String]

        public enum Level: String, Codable, Sendable, Equatable, CaseIterable {
            case low, medium, high
        }

        public init(overall: Level, uncertain: [String] = []) {
            self.overall = overall
            self.uncertain = uncertain
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            overall = try container.decode(Level.self, forKey: .overall)
            uncertain = try container.decodeIfPresent([String].self, forKey: .uncertain) ?? []
        }
    }

    // MARK: - Coding

    /// Only `encode(to:)` is hand-written; `init(from:)` stays synthesised and is
    /// driven by `ContinuityPlanDecoder.decoder`. The two dates have different wire
    /// shapes — an instant and a bare day — which no single `JSONEncoder` date
    /// strategy can express, and the round trip has to stay schema-exact because it
    /// is what the store persists.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(planId, forKey: .planId)
        try container.encode(ContinuityPlanDates.dateTimeString(issuedAt), forKey: .issuedAt)
        try container.encode(clinician, forKey: .clinician)
        try container.encode(patientFirstName, forKey: .patientFirstName)
        try container.encode(goal, forKey: .goal)
        try container.encode(triggers, forKey: .triggers)
        try container.encode(allowedInterventions, forKey: .allowedInterventions)
        try container.encode(prohibitedTopics, forKey: .prohibitedTopics)
        try container.encode(escalationRules, forKey: .escalationRules)
        try container.encode(reviewDate.map(ContinuityPlanDates.dayString), forKey: .reviewDate)
        try container.encode(patientSummary, forKey: .patientSummary)
        try container.encode(confidence, forKey: .confidence)
        // Encoded only when present, so a plan with no taper is byte-identical to the
        // v1 shape and the QR stays as small as it was.
        try container.encodeIfPresent(taper, forKey: .taper)
    }

    // MARK: - Life

    /// The instant after which this plan is no longer honoured: the end of the
    /// review day, or `issuedAt + maximumLifeWithoutReviewDate` when the clinician
    /// named no review.
    public func expiry(calendar: Calendar = .current) -> Date {
        guard let reviewDate else { return issuedAt.addingTimeInterval(Self.maximumLifeWithoutReviewDate) }
        // Through the *end* of the review day — a plan reviewed today is still the
        // plan until today is over.
        return calendar.startOfDay(for: reviewDate).addingTimeInterval(86_400)
    }

    /// True while the plan still speaks for the clinician. An expired plan is kept
    /// (the patient can see it lapsed) but never consulted.
    public func isActive(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        now < expiry(calendar: calendar)
    }

    /// Whether the clinician themself named this topic. Distinct from "Puffley
    /// refuses it": `medication` is refused with or without a plan, and only this
    /// says the *clinician* asked for it — which is the only thing that licenses
    /// copy naming them.
    public func prohibits(_ topic: ProhibitedTopic) -> Bool {
        prohibitedTopics.contains { $0.topic == topic }
    }
}
