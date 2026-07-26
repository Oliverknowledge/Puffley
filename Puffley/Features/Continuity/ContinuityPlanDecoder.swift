import Foundation

/// Why a payload was refused. Every case names the *specific* thing that was wrong,
/// because a clinician holding a phone at an appointment needs to know whether to
/// re-issue the plan or check the app version — "invalid code" tells them nothing.
public enum ContinuityPlanError: Error, Equatable {
    /// Not a Puffley plan code at all (wrong scheme, wrong host, no payload).
    case notAPlanCode
    /// The wire or document version is one this build does not implement.
    case unsupportedVersion(found: String)
    /// Base64url or gzip could not be undone.
    case undecodablePayload
    /// Bigger than any legitimate plan; refused before it is parsed.
    case payloadTooLarge
    /// Well-formed transport, but not JSON, or not a JSON object.
    case notJSONObject
    /// A key the schema does not define. Refused rather than ignored.
    case unknownField(String)
    /// A required field is missing, the wrong type, over a documented limit, or an
    /// enum value this build does not implement.
    case invalidField(String, reason: String)
    /// Valid, but its review date has already passed — refused at import rather
    /// than stored inert.
    case alreadyExpired
    /// The document was good; persisting it was not.
    case couldNotSave

    /// What the import screen says. Never blames the person holding the phone.
    public var patientMessage: String {
        switch self {
        case .notAPlanCode:
            return "That doesn't look like a Puffley plan code. It should start with puffley://plan — check you copied the whole thing."
        case .unsupportedVersion(let found):
            return "This plan was made for a newer version of Puffley (version \(found)). Update the app, then try again."
        case .undecodablePayload, .payloadTooLarge, .notJSONObject:
            // Overwhelmingly a half-copied paste. Nothing was imported, so the advice
            // is to send the person back for the whole code rather than to worry.
            return "That code didn't come through in one piece — some of it looks to be missing. Copy the whole code and try again, or ask your clinician to show it."
        case .unknownField, .invalidField:
            return "Puffley couldn't read this plan safely, so it hasn't used any of it. Ask your clinician to issue it again."
        case .alreadyExpired:
            return "This plan's review date has already passed, so Puffley hasn't taken it on. Ask your clinician for a current one."
        case .couldNotSave:
            return "Puffley couldn't save the plan on this device. Nothing has changed — try importing it again."
        }
    }

    /// For the clinician standing next to the patient, and for logs. Precise on
    /// purpose: the whole point of failing closed is that someone can fix the cause.
    public var diagnostic: String {
        switch self {
        case .notAPlanCode: return "Not a puffley://plan code."
        case .unsupportedVersion(let found): return "Unsupported version: \(found)."
        case .undecodablePayload: return "Payload is not valid base64url (or gzipped base64url)."
        case .payloadTooLarge: return "Payload exceeds \(ContinuityPlanDecoder.maximumJSONBytes) bytes."
        case .notJSONObject: return "Payload is not a JSON object."
        case .unknownField(let key): return "Unknown field '\(key)' — the schema forbids additional properties."
        case .invalidField(let key, let reason): return "Field '\(key)': \(reason)"
        case .alreadyExpired: return "reviewDate has already passed."
        case .couldNotSave: return "The plan validated but could not be persisted."
        }
    }
}

/// Turns plan JSON into a `ContinuityPlan`, or refuses the whole document.
///
/// **There is no partial apply.** A plan is a clinician's instruction set; applying
/// the half of it that parsed would produce an instruction set no clinician ever
/// issued. So every check below rejects the document rather than repairing,
/// defaulting or dropping — including an unrecognised `prohibitedTopics` value,
/// where dropping the element would silently *remove a prohibition*.
///
/// **Unknown keys are rejected too**, matching the schema's `additionalProperties:
/// false`. The single exception is `outOfScope`, which the schema defines but marks
/// clinician-only; it is dropped rather than stored, so it can never reach a patient
/// surface. `ContinuityPlanError.unknownField` names the offending key so the
/// clinician tool can be fixed rather than guessed at.
public enum ContinuityPlanDecoder {

    /// A generous ceiling on decompressed plan JSON. A v1 plan is ~2 KB; a QR code
    /// tops out near 3 KB of binary. Anything past this is refused before parsing.
    public static let maximumJSONBytes = 64 * 1024

    /// Keys the schema defines on the plan object.
    static let knownFields: Set<String> = [
        "schemaVersion", "planId", "issuedAt", "clinician", "patientFirstName",
        "goal", "triggers", "allowedInterventions", "prohibitedTopics",
        "escalationRules", "reviewDate", "patientSummary", "confidence", "taper",
    ]

    /// Defined by the schema but clinician-side only. Accepted on the wire and
    /// dropped here, so it is never stored and never rendered.
    static let droppedFields: Set<String> = ["outOfScope"]

    public static func decode(_ json: Data) throws -> ContinuityPlan {
        guard json.count <= maximumJSONBytes else { throw ContinuityPlanError.payloadTooLarge }

        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else {
            throw ContinuityPlanError.notJSONObject
        }
        // Version first: an unsupported document must be refused before any of its
        // fields are read, so a v2 field can never be interpreted with v1 meaning.
        guard let version = object["schemaVersion"] as? Int else {
            throw ContinuityPlanError.invalidField("schemaVersion", reason: "missing or not an integer")
        }
        // A range rather than an equality: v1 predates `taper` and decodes with it nil,
        // which is exactly standalone behaviour. Refusing an older plan outright would
        // punish it for missing a field that did not exist when it was issued.
        guard ContinuityPlan.supportedSchemaVersions.contains(version) else {
            throw ContinuityPlanError.unsupportedVersion(found: String(version))
        }
        // A v1 document may not carry a v2 field: that would mean a plan claiming an
        // older contract while relying on newer meaning.
        if version < 2, object["taper"] != nil {
            throw ContinuityPlanError.invalidField("taper", reason: "not part of schema version 1")
        }
        for key in object.keys where !knownFields.contains(key) && !droppedFields.contains(key) {
            throw ContinuityPlanError.unknownField(key)
        }

        let plan: ContinuityPlan
        do {
            plan = try decoder.decode(ContinuityPlan.self, from: json)
        } catch let error as DecodingError {
            throw ContinuityPlanError.invalidField(path(of: error), reason: reason(for: error))
        }
        try validate(plan)
        return plan
    }

    // MARK: - Limits from the schema

    /// The schema's own `maxItems` / `maxLength`, re-checked here. `JSONDecoder`
    /// enforces types and presence; it cannot enforce a length, and a 4,000-character
    /// "goal" would otherwise be rendered straight into the UI.
    static func validate(_ plan: ContinuityPlan) throws {
        try require(!plan.planId.trimmed.isEmpty, "planId", "must not be empty")
        try require(!plan.clinician.displayName.trimmed.isEmpty, "clinician.displayName", "must not be empty")
        try require(plan.clinician.displayName.count <= 60, "clinician.displayName", "exceeds 60 characters")
        try require(plan.patientFirstName.count <= 60, "patientFirstName", "exceeds 60 characters")

        try validate(sourced: plan.goal, at: "goal")
        try require(plan.triggers.count <= 4, "triggers", "exceeds 4 items")
        for (i, trigger) in plan.triggers.enumerated() { try validate(sourced: trigger, at: "triggers[\(i)]") }

        try require(plan.allowedInterventions.count <= 4, "allowedInterventions", "exceeds 4 items")
        for (i, item) in plan.allowedInterventions.enumerated() {
            try validate(sourced: ContinuityPlan.SourcedText(text: item.text, source: item.source),
                         at: "allowedInterventions[\(i)]")
        }

        try require(plan.prohibitedTopics.count <= 6, "prohibitedTopics", "exceeds 6 items")
        for (i, item) in plan.prohibitedTopics.enumerated() {
            try validate(source: item.source, at: "prohibitedTopics[\(i)]")
        }

        try require(plan.escalationRules.count <= 3, "escalationRules", "exceeds 3 items")
        for (i, rule) in plan.escalationRules.enumerated() {
            try require(!rule.condition.trimmed.isEmpty, "escalationRules[\(i)].condition", "must not be empty")
            try require(rule.condition.count <= 120, "escalationRules[\(i)].condition", "exceeds 120 characters")
            try validate(source: rule.source, at: "escalationRules[\(i)]")
        }

        if let summary = plan.patientSummary {
            try require(summary.count <= 320, "patientSummary", "exceeds 320 characters")
        }
        try require(plan.confidence.uncertain.count <= 4, "confidence.uncertain", "exceeds 4 items")
        for (i, note) in plan.confidence.uncertain.enumerated() {
            try require(note.count <= 120, "confidence.uncertain[\(i)]", "exceeds 120 characters")
        }

        if let taper = plan.taper { try validate(taper: taper) }
    }

    /// The taper is the one part of a plan that becomes a number the app runs on, so it
    /// is checked harder than the display-only fields: each count must be a plain
    /// integer inside the range onboarding accepts, and the rate must be one the app can
    /// actually express. A value that passed here but failed later would be a plan the
    /// clinician approved and the patient could never use.
    private static func validate(taper: ContinuityPlan.Taper) throws {
        try validate(count: taper.currentPerDay, at: "taper.currentPerDay")
        // Only a target may be zero — see `Taper.targetCountRange`.
        if let target = taper.targetPerDay {
            try validate(count: target, at: "taper.targetPerDay",
                         range: ContinuityPlan.Taper.targetCountRange)
        }
        if let reaches = taper.reachesPerDay { try validate(count: reaches, at: "taper.reachesPerDay") }

        // A plan may only ever ask for less. A target above the starting number would
        // be a plan to increase someone's nicotine use.
        if let target = taper.targetPerDay, target.value > taper.currentPerDay.value {
            throw ContinuityPlanError.invalidField("taper.targetPerDay",
                                                   reason: "is higher than the starting number")
        }

        if let percent = taper.weeklyReductionPercent {
            try require(ContinuityPlan.Taper.allowedWeeklyPercents.contains(percent),
                        "taper.weeklyReductionPercent",
                        "must be one of 5, 10 or 15 — the rates the app can run")
        }
    }

    /// A sourced number. `SourcedCount` makes the type an `Int` already, so all that is
    /// left is the range and the same "every item needs the clinician's own words" rule
    /// every other sourced item is held to.
    private static func validate(count: ContinuityPlan.SourcedCount, at path: String,
                                 range: ClosedRange<Int> = ContinuityPlan.Taper.dailyCountRange) throws {
        try require(range.contains(count.value), "\(path).value",
                    "must be between \(range.lowerBound) and \(range.upperBound)")
        try validate(source: count.source, at: path)
    }

    private static func validate(sourced: ContinuityPlan.SourcedText, at path: String) throws {
        try require(!sourced.text.trimmed.isEmpty, "\(path).text", "must not be empty")
        try require(sourced.text.count <= 90, "\(path).text", "exceeds 90 characters")
        try validate(source: sourced.source, at: path)
    }

    /// The verbatim quote. Empty is a rejection, not a blank: an item with no source
    /// is an item no clinician can be shown to have said.
    private static func validate(source: String, at path: String) throws {
        try require(!source.trimmed.isEmpty, "\(path).source", "must not be empty — every item needs the clinician's own words")
        try require(source.count <= 400, "\(path).source", "exceeds 400 characters")
    }

    private static func require(_ condition: Bool, _ field: String, _ reason: String) throws {
        guard condition else { throw ContinuityPlanError.invalidField(field, reason: reason) }
    }

    // MARK: - Coding

    /// `issuedAt` is a date-time and `reviewDate` is a plain day, so one strategy has
    /// to read both. Tried in that order; anything else is a decode failure.
    ///
    /// Built per call rather than held in a `static let`: `JSONDecoder` is not
    /// `Sendable`, and the rest of the app builds its decoders the same way.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            guard let date = ContinuityPlanDates.parse(raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "not an ISO-8601 date-time or yyyy-MM-dd date"))
            }
            return date
        }
        return decoder
    }

    private static func path(of error: DecodingError) -> String {
        let keys: [CodingKey]
        switch error {
        case .keyNotFound(let key, let context): keys = context.codingPath + [key]
        case .typeMismatch(_, let context), .valueNotFound(_, let context),
             .dataCorrupted(let context): keys = context.codingPath
        @unknown default: keys = []
        }
        let joined = keys.map(\.stringValue).joined(separator: ".")
        return joined.isEmpty ? "(document)" : joined
    }

    private static func reason(for error: DecodingError) -> String {
        switch error {
        case .keyNotFound: return "missing"
        case .typeMismatch(let type, _): return "wrong type, expected \(type)"
        case .valueNotFound(let type, _): return "null where \(type) was required"
        case .dataCorrupted(let context): return context.debugDescription
        @unknown default: return "could not be read"
        }
    }
}

/// The two date shapes the schema uses: an absolute instant for `issuedAt`, and a
/// bare calendar day for `reviewDate`. The bare day is read in the *device's* zone,
/// because "reviewed on the 1st" is a date on a wall calendar, not an instant — and
/// reading it as UTC would retire the plan a day early west of Greenwich.
enum ContinuityPlanDates {
    static func parse(_ raw: String) -> Date? { dateTime(raw) ?? day(raw) }

    static func dateTime(_ raw: String) -> Date? {
        withFractional.date(from: raw) ?? withoutFractional.date(from: raw)
    }

    static func day(_ raw: String) -> Date? { dayFormatter.date(from: raw) }

    static func dateTimeString(_ date: Date) -> String { withoutFractional.string(from: date) }

    static func dayString(_ date: Date) -> String { dayFormatter.string(from: date) }

    // Formatters are built per call, not cached in a `static let`: neither
    // `ISO8601DateFormatter` nor `DateFormatter` is `Sendable`, and importing a plan
    // happens once, by hand, at an appointment.

    private static var withFractional: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }

    private static var withoutFractional: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }

    private static var dayFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
}

// `trimmed` now lives on `String` in ClinicStrings.swift, shared with the
// clinician-side feature that authors these plans. Same behaviour, one definition.
