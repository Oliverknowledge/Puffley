import XCTest
@testable import Puffley

/// `PreparationEvidenceBuilder` maps the frozen `RecoveryInsight` into the
/// minimal `PreparationEvidencePacket` (claude-planner-api-contract §1). These
/// tests prove the gate (no window / insufficient => no packet), the exact
/// fact-for-fact mapping, the comparison-gating rules, and — the security
/// property — that the encoded JSON leaks no dates/timestamps and carries only
/// the documented keys.
final class PacketPrivacyTests: XCTestCase {

    private let allOptions = [2, 5, 10, 15]

    // MARK: - Build gate (§1 "refuses to build", §9 entry rule)

    func testReturnsNilWhenNoRiskWindow() {
        let insight = CP.insight(window: nil, confidence: .established)
        XCTAssertNil(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five),
                     "no risk window => nothing to narrate => nil packet")
    }

    func testReturnsNilWhenConfidenceInsufficient() {
        let insight = CP.insight(confidence: .insufficient)
        XCTAssertNil(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five),
                     "insufficient evidence => nil packet, never a manufactured insight")
    }

    func testBuildsWhenQualifyingWindowExists() {
        let insight = CP.insight()
        XCTAssertNotNil(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five))
    }

    // MARK: - Fact-for-fact mapping (§1)

    func testPacketFieldsEqualInsightDerivedFacts() throws {
        let insight = CP.insight(confidence: .established, logging: .stable)
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .ten))
        let window = try XCTUnwrap(insight.riskWindow)

        XCTAssertEqual(packet.schemaVersion, ClaudeSchema.request)
        XCTAssertEqual(packet.startHourLocal, window.startHour)
        XCTAssertEqual(packet.endHourLocal, window.endHour)
        XCTAssertEqual(packet.timeWindowLabel,
                       ClaudeWindowText.label(startHour: window.startHour, endHour: window.endHour))
        XCTAssertEqual(packet.timeWindowLabel, "4–6 PM", "16..18 renders as 4–6 PM")
        XCTAssertEqual(packet.topBucketCount, window.eventCount, "topBucketCount == window.eventCount (c1)")
        XCTAssertEqual(packet.runnerUpBucketCount, window.runnerUpCount)
        XCTAssertEqual(packet.totalRiskEvents, insight.evidence.totalEvents)
        XCTAssertEqual(packet.observationDays, insight.evidence.observationSpanDays)
        XCTAssertEqual(packet.distinctTopBucketDays, window.distinctDays)
        XCTAssertEqual(packet.currentDelayOptionsMinutes, allOptions, "delay presets [2,5,10,15]")
        XCTAssertEqual(packet.selectedDefaultDelayMinutes, 10, "defaultDelay .ten => 10")
        XCTAssertEqual(packet.allowedReplacementActions, ClaudeActionCatalog.replacement)
        XCTAssertEqual(packet.allowedEnvironmentalActions, ClaudeActionCatalog.environmental)
    }

    // MARK: - Confidence mapping (§1: established -> established, else tentative)

    func testConfidenceEstablishedMapsToEstablished() throws {
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(
            from: CP.insight(confidence: .established), defaultDelay: .five))
        XCTAssertEqual(packet.confidence, .established)
    }

    func testConfidenceTentativeMapsToTentative() throws {
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(
            from: CP.insight(confidence: .tentative), defaultDelay: .five))
        XCTAssertEqual(packet.confidence, .tentative)
    }

    // MARK: - Logging consistency maps through

    func testLoggingConsistencyMapsThrough() throws {
        let cases: [(LoggingConsistency, LoggingConsistencyLabel)] = [
            (.stable, .stable), (.unstable, .unstable), (.unknown, .unknown),
        ]
        for (input, expected) in cases {
            let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(
                from: CP.insight(logging: input), defaultDelay: .five))
            XCTAssertEqual(packet.loggingConsistency, expected, "\(input) should map to \(expected)")
        }
    }

    // MARK: - Preparedness comparison gating (§1)

    func testComparisonPresentWhenAvailableAndLoggingStable() throws {
        let insight = CP.insight(logging: .stable, comparison: CP.defaultComparison)
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five))
        let facts = try XCTUnwrap(packet.preparednessComparison,
                                  "comparison should travel when valid AND logging stable")
        XCTAssertEqual(facts.preparedResisted, CP.defaultComparison.preparedResisted)
        XCTAssertEqual(facts.preparedTotal, CP.defaultComparison.preparedTotal)
        XCTAssertEqual(facts.unpreparedResisted, CP.defaultComparison.unpreparedResisted)
        XCTAssertEqual(facts.unpreparedTotal, CP.defaultComparison.unpreparedTotal)
    }

    func testComparisonNilWhenInsightHasNoComparison() throws {
        let insight = CP.insight(logging: .stable, comparison: nil)
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five))
        XCTAssertNil(packet.preparednessComparison)
    }

    func testComparisonSuppressedWhenLoggingUnstableEvenIfPresent() throws {
        let insight = CP.insight(logging: .unstable, comparison: CP.defaultComparison)
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five))
        XCTAssertNil(packet.preparednessComparison,
                     "an unstable-logging comparison must never leave the device (§1)")
    }

    /// Contract §1: the preparedness comparison travels ONLY when logging is
    /// `.stable`. The builder now gates on `== .stable`, so a comparison with
    /// `.unknown` (or `.unstable`) logging is suppressed — a hard privacy boundary
    /// enforced in the builder, not merely relied upon from the engine upstream.
    func testComparisonSuppressedUnlessLoggingStable() throws {
        for logging in [LoggingConsistency.unknown, .unstable] {
            let insight = CP.insight(logging: logging, comparison: CP.defaultComparison)
            let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: insight, defaultDelay: .five))
            XCTAssertNil(packet.preparednessComparison,
                         "comparison must be nil for \(logging) logging (§1: .stable only)")
        }
        let stable = CP.insight(logging: .stable, comparison: CP.defaultComparison)
        let packet = try XCTUnwrap(PreparationEvidenceBuilder.packet(from: stable, defaultDelay: .five))
        XCTAssertNotNil(packet.preparednessComparison, "comparison present when logging is .stable")
    }

    // MARK: - Privacy: encoded JSON has no dates/timestamps, only documented keys

    private let documentedKeys: Set<String> = [
        "schemaVersion", "timeWindowLabel", "startHourLocal", "endHourLocal",
        "totalRiskEvents", "topBucketCount", "runnerUpBucketCount", "observationDays",
        "distinctTopBucketDays", "confidence", "loggingConsistency",
        "currentDelayOptionsMinutes", "selectedDefaultDelayMinutes",
        "allowedReplacementActions", "allowedEnvironmentalActions", "preparednessComparison",
    ]

    /// Substrings that would indicate raw temporal / identifying data leaking into
    /// the packet. `startHourLocal` / `endHourLocal` are hour-of-day integers, not
    /// timestamps, so "hour" is intentionally NOT forbidden.
    private let forbiddenKeySubstrings = ["timestamp", "date", "createdat", "startedat",
                                          "endedat", "firedate", "uuid"]

    private func allKeys(in object: Any) -> Set<String> {
        var keys = Set<String>()
        if let dict = object as? [String: Any] {
            for (k, v) in dict { keys.insert(k); keys.formUnion(allKeys(in: v)) }
        } else if let array = object as? [Any] {
            for v in array { keys.formUnion(allKeys(in: v)) }
        }
        return keys
    }

    private func topLevelKeys(_ packet: PreparationEvidencePacket) throws -> Set<String> {
        let data = try JSONEncoder().encode(packet)
        let obj = try JSONSerialization.jsonObject(with: data)
        let dict = try XCTUnwrap(obj as? [String: Any])
        return Set(dict.keys)
    }

    func testEncodedPacketTopLevelKeysAreExactlyDocumented_WithComparison() throws {
        let packet = CP.packet(comparison: CP.comparisonFacts)
        let keys = try topLevelKeys(packet)
        XCTAssertEqual(keys, documentedKeys, "packet must expose exactly the documented keys")
    }

    func testEncodedPacketOmitsComparisonKeyWhenNil() throws {
        let packet = CP.packet(comparison: nil)
        let keys = try topLevelKeys(packet)
        XCTAssertEqual(keys, documentedKeys.subtracting(["preparednessComparison"]),
                       "nil comparison => the key is omitted entirely")
    }

    func testEncodedPacketHasNoDateOrTimestampKeysAnywhere() throws {
        let packet = CP.packet(comparison: CP.comparisonFacts)
        let data = try JSONEncoder().encode(packet)
        let obj = try JSONSerialization.jsonObject(with: data)
        let keys = allKeys(in: obj).map { $0.lowercased() }
        for key in keys {
            for forbidden in forbiddenKeySubstrings {
                XCTAssertFalse(key.contains(forbidden),
                               "privacy leak: key '\(key)' contains forbidden substring '\(forbidden)'")
            }
        }
    }

    func testNestedActionAndComparisonKeysAreOnlyDocumentedShapes() throws {
        let packet = CP.packet(comparison: CP.comparisonFacts)
        let data = try JSONEncoder().encode(packet)
        let obj = try JSONSerialization.jsonObject(with: data)
        let dict = try XCTUnwrap(obj as? [String: Any])

        let actions = try XCTUnwrap(dict["allowedReplacementActions"] as? [[String: Any]])
        for action in actions {
            XCTAssertEqual(Set(action.keys), ["id", "label"], "actions expose only id + label")
        }

        let comparison = try XCTUnwrap(dict["preparednessComparison"] as? [String: Any])
        XCTAssertEqual(Set(comparison.keys),
                       ["preparedResisted", "preparedTotal", "unpreparedResisted", "unpreparedTotal"],
                       "comparison exposes only the four descriptive counts — no dates")
    }
}
