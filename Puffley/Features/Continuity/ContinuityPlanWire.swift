import Foundation

/// The wire form of a plan, expanded back into the schema.
///
/// A QR code holds around 3 KB, and a rich plan does not fit twice over, so the
/// clinician encoder ships a **key-compacted** document: `planId` travels as `i`,
/// `issuedAt` as `t`, each `{text, source}` pair as `{x, s}`, and any empty array or
/// null is dropped entirely. This is a transport encoding, not a second schema —
/// `shared/continuity-plan-schema.json` remains the only definition of what a plan
/// *is*.
///
/// **Nothing here validates.** Expansion is a rename, and it is deliberately the only
/// thing this type does: the expanded document goes straight to
/// `ContinuityPlanDecoder`, so both wire forms are held to one identical set of
/// rules, and a compacted plan cannot slip past a check the schema form would fail.
///
/// **Absent is expanded to empty, never to invented content.** The encoder prunes
/// `[]` and `null` to save bytes, so restoring them is lossless. What it does *not*
/// do is supply a default the clinician never gave: an intervention with no `k` stays
/// kind-less rather than becoming `other`, because "unspecified" and "other" are
/// different answers and only one of them was actually said.
enum ContinuityPlanWire {

    /// Compact keys that only ever appear in the wire form. Any one of them means
    /// this is a compacted document; none of them means it is already the schema.
    static let signature: Set<String> = ["i", "t", "c", "n", "g", "cf"]

    static let topLevelKeys: Set<String> =
        ["i", "t", "c", "n", "g", "tr", "ai", "pt", "er", "rd", "ps", "cf", "tp"]

    /// Schema JSON, whichever form arrived. A document already carrying
    /// `schemaVersion` is passed through untouched.
    static func schemaJSON(from data: Data) throws -> Data {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ContinuityPlanError.notJSONObject
        }
        guard object["schemaVersion"] == nil else { return data }
        guard !signature.isDisjoint(with: object.keys) else {
            // Neither form. Handed on unchanged so the decoder reports the missing
            // `schemaVersion` rather than this type inventing a worse error.
            return data
        }
        return try JSONSerialization.data(withJSONObject: try expand(object))
    }

    // MARK: - Expansion

    private static func expand(_ wire: [String: Any]) throws -> [String: Any] {
        for key in wire.keys where !topLevelKeys.contains(key) {
            throw ContinuityPlanError.unknownField(key)
        }
        var plan: [String: Any] = [
            // **Not `supportedSchemaVersion`.** That constant is what this build
            // *writes*; using it here would relabel a compact plan as whatever the
            // current build happens to be, so a v1 QR made last month would expand
            // claiming v2 and be judged against a contract it was never written to.
            // A compact plan is v1 unless it carries a v2-only field (`tp`), which the
            // taper branch below sets explicitly.
            "schemaVersion": 1,
            "planId": try string(wire, "i"),
            "issuedAt": try string(wire, "t"),
            "clinician": ["displayName": try string(wire, "c")],
            "patientFirstName": try string(wire, "n"),
            "goal": try sourced(try object(wire, "g"), at: "g"),
            "triggers": try list(wire, "tr").enumerated().map {
                try sourced(try asObject($1, at: "tr[\($0)]"), at: "tr[\($0)]")
            },
            "allowedInterventions": try list(wire, "ai").enumerated().map {
                try intervention(try asObject($1, at: "ai[\($0)]"), at: "ai[\($0)]")
            },
            "prohibitedTopics": try list(wire, "pt").enumerated().map {
                try prohibition(try asObject($1, at: "pt[\($0)]"), at: "pt[\($0)]")
            },
            "escalationRules": try list(wire, "er").enumerated().map {
                try escalation(try asObject($1, at: "er[\($0)]"), at: "er[\($0)]")
            },
            "confidence": try confidence(try object(wire, "cf")),
        ]
        // Pruned by the encoder when null; restored as null, which the schema allows.
        plan["reviewDate"] = try optionalString(wire, "rd") ?? NSNull()
        plan["patientSummary"] = try optionalString(wire, "ps") ?? NSNull()
        // Absent rather than null when there is no taper: the field is optional in the
        // schema, and a v1-shaped plan should expand to exactly the v1 document.
        if let compact = wire["tp"] {
            plan["schemaVersion"] = 2
            plan["taper"] = try taper(try asObject(compact, at: "tp"))
        }
        return plan
    }

    /// The compact taper. `p` is a plain integer (the weekly percent); the counts are
    /// `{v, s}` pairs, carrying their quotes through the QR unchanged.
    private static func taper(_ item: [String: Any]) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["c", "g", "p", "r"], at: "tp")
        var out: [String: Any] = [
            "currentPerDay": try count(try object(item, "c"), at: "tp.c"),
        ]
        if let goal = item["g"] {
            out["targetPerDay"] = try count(try asObject(goal, at: "tp.g"), at: "tp.g")
        }
        if let reaches = item["r"] {
            out["reachesPerDay"] = try count(try asObject(reaches, at: "tp.r"), at: "tp.r")
        }
        if let percent = item["p"] {
            guard let value = percent as? Int else {
                throw ContinuityPlanError.invalidField("tp.p", reason: "must be an integer")
            }
            out["weeklyReductionPercent"] = value
        }
        return out
    }

    /// A sourced number in compact form: `v` the integer, `s` the verbatim quote.
    private static func count(_ item: [String: Any], at path: String) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["v", "s"], at: path)
        guard let value = item["v"] as? Int else {
            throw ContinuityPlanError.invalidField("\(path).v", reason: "must be an integer")
        }
        return ["value": value, "source": try string(item, "s", at: path)]
    }

    private static func sourced(_ item: [String: Any], at path: String) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["x", "s"], at: path)
        return ["text": try string(item, "x", at: path), "source": try string(item, "s", at: path)]
    }

    private static func intervention(_ item: [String: Any], at path: String) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["x", "s", "k"], at: path)
        var expanded: [String: Any] = ["text": try string(item, "x", at: path),
                                       "source": try string(item, "s", at: path)]
        // Absent stays absent — see the note on invented defaults above.
        if let kind = try optionalString(item, "k", at: path) { expanded["kind"] = kind }
        return expanded
    }

    private static func prohibition(_ item: [String: Any], at path: String) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["p", "s"], at: path)
        return ["topic": try string(item, "p", at: path), "source": try string(item, "s", at: path)]
    }

    private static func escalation(_ item: [String: Any], at path: String) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["d", "a", "s"], at: path)
        return ["condition": try string(item, "d", at: path),
                "action": try string(item, "a", at: path),
                "source": try string(item, "s", at: path)]
    }

    private static func confidence(_ item: [String: Any]) throws -> [String: Any] {
        try reject(unknownIn: item, allowed: ["o", "u"], at: "cf")
        var expanded: [String: Any] = ["overall": try string(item, "o", at: "cf")]
        if let uncertain = item["u"] {
            guard let notes = uncertain as? [String] else {
                throw ContinuityPlanError.invalidField("cf.u", reason: "expected an array of strings")
            }
            expanded["uncertain"] = notes
        }
        return expanded
    }

    // MARK: - Reading

    private static func reject(unknownIn item: [String: Any], allowed: Set<String>,
                               at path: String) throws {
        for key in item.keys where !allowed.contains(key) {
            throw ContinuityPlanError.unknownField("\(path).\(key)")
        }
    }

    private static func string(_ item: [String: Any], _ key: String,
                               at path: String? = nil) throws -> String {
        guard let value = item[key] as? String else {
            throw ContinuityPlanError.invalidField(field(key, at: path), reason: "missing or not a string")
        }
        return value
    }

    private static func optionalString(_ item: [String: Any], _ key: String,
                                       at path: String? = nil) throws -> String? {
        guard let value = item[key], !(value is NSNull) else { return nil }
        guard let string = value as? String else {
            throw ContinuityPlanError.invalidField(field(key, at: path), reason: "not a string")
        }
        return string
    }

    private static func object(_ item: [String: Any], _ key: String) throws -> [String: Any] {
        guard let value = item[key] as? [String: Any] else {
            throw ContinuityPlanError.invalidField(key, reason: "missing or not an object")
        }
        return value
    }

    private static func asObject(_ value: Any, at path: String) throws -> [String: Any] {
        guard let object = value as? [String: Any] else {
            throw ContinuityPlanError.invalidField(path, reason: "not an object")
        }
        return object
    }

    /// An absent array is an empty one: the encoder prunes `[]` to save bytes.
    private static func list(_ item: [String: Any], _ key: String) throws -> [Any] {
        guard let value = item[key] else { return [] }
        guard let array = value as? [Any] else {
            throw ContinuityPlanError.invalidField(key, reason: "not an array")
        }
        return array
    }

    private static func field(_ key: String, at path: String?) -> String {
        path.map { "\($0).\(key)" } ?? key
    }
}
