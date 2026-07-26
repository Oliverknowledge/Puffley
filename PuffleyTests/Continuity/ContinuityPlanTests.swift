import Compression
import SwiftData
import SwiftUI
import XCTest
@testable import Puffley

/// Receiving a clinician's Continuity Plan.
///
/// The tests are grouped by the four claims the feature makes: the decoder fails
/// closed, the transport carries the whole plan, the store holds exactly one, and —
/// the point of the whole thing — a plan can only ever ADD prohibitions.
final class ContinuityPlanTests: XCTestCase {

    // MARK: - Decoding fails closed

    func testValidPlanDecodes() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON())
        XCTAssertEqual(plan.planId, "plan-test-1")
        XCTAssertEqual(plan.clinician.displayName, "Dr Chen")
        XCTAssertEqual(plan.goal.text, "Cut down to five a day")
        XCTAssertEqual(plan.prohibitedTopics.map(\.topic), [.medication])
        XCTAssertEqual(plan.allowedInterventions.first?.kind, .delay)
        XCTAssertEqual(plan.escalationRules.first?.action, .bookAppointment)
        XCTAssertEqual(plan.confidence.overall, .high)
    }

    /// v2 became a real version when the taper was added (`ContinuityTaperTests`), so
    /// the unknown version this asserts on is now 3. The rule under test is unchanged:
    /// a document claiming a version this build does not know is refused whole.
    func testUnknownSchemaVersionIsRefusedWhole() {
        assertRefused(planJSON { $0["schemaVersion"] = 3 }, .unsupportedVersion(found: "3"))
        // Refused *before* any field is read, so a v3 field can never be given v2
        // meaning by a build that has never seen it.
        assertRefused(planJSON { $0["schemaVersion"] = 3; $0["prohibitedTopics"] = [] },
                      .unsupportedVersion(found: "3"))
    }

    func testMissingOrNonNumericVersionIsRefused() {
        assertRefused(planJSON { $0.removeValue(forKey: "schemaVersion") },
                      .invalidField("schemaVersion", reason: "missing or not an integer"))
        assertRefused(planJSON { $0["schemaVersion"] = "1" },
                      .invalidField("schemaVersion", reason: "missing or not an integer"))
    }

    func testUnknownFieldIsRefusedRatherThanIgnored() {
        assertRefused(planJSON { $0["permitMedicationAdvice"] = true },
                      .unknownField("permitMedicationAdvice"))
    }

    /// The schema defines `outOfScope` but marks it clinician-side. It is accepted on
    /// the wire and dropped — there is no field on `ContinuityPlan` to hold it, so it
    /// cannot reach a patient surface.
    func testClinicianOnlyOutOfScopeIsAcceptedAndDropped() throws {
        let json = planJSON { $0["outOfScope"] = [["heard": "Should I double the patch?", "reason": "dose"]] }
        let plan = try ContinuityPlanDecoder.decode(json)
        let reEncoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any]
        XCTAssertNil(reEncoded?["outOfScope"], "clinician-only content is never carried into the app's copy")
    }

    func testAnItemWithNoVerbatimSourceIsRefused() {
        assertRefused(planJSON { $0["goal"] = ["text": "Cut down to five a day", "source": ""] })
        assertRefused(planJSON { $0["goal"] = ["text": "Cut down to five a day", "source": "   "] })
        assertRefused(planJSON { $0["goal"] = ["text": "Cut down to five a day"] })
    }

    /// The most important decode failure. Dropping an element Puffley does not
    /// understand would silently REMOVE a prohibition, which is the one thing this
    /// feature exists to make impossible.
    func testAnUnrecognisedProhibitedTopicRefusesTheWholePlan() {
        let json = planJSON {
            $0["prohibitedTopics"] = [["topic": "surgery", "source": "Nothing about the operation."]]
        }
        XCTAssertThrowsError(try ContinuityPlanDecoder.decode(json)) { error in
            guard case ContinuityPlanError.invalidField = error else {
                return XCTFail("expected invalidField, got \(error)")
            }
        }
    }

    func testSchemaLimitsAreEnforced() {
        assertRefused(planJSON { $0["goal"] = ["text": String(repeating: "a", count: 91), "source": "said it"] })
        assertRefused(planJSON { plan in
            plan["prohibitedTopics"] = (0..<7).map { _ in ["topic": "medication", "source": "said it"] }
        })
        assertRefused(planJSON { $0["patientSummary"] = String(repeating: "a", count: 321) })
        assertRefused(planJSON { $0["clinician"] = ["displayName": ""] })
    }

    func testGarbageIsNotAPlan() {
        assertRefused(Data("not json".utf8), .notJSONObject)
        assertRefused(Data("[1,2,3]".utf8), .notJSONObject)
    }

    func testRoundTripThroughTheStoreFormatPreservesEverything() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON())
        let reDecoded = try ContinuityPlanDecoder.decode(JSONEncoder().encode(plan))
        XCTAssertEqual(plan, reDecoded, "the persisted form must re-validate identically")
    }

    // MARK: - The code carries the plan

    func testFullURLDecodes() throws {
        let code = ContinuityPlanCode.makeCode(json: planJSON())
        XCTAssertTrue(code.hasPrefix("puffley://plan?v=1&d="))
        XCTAssertEqual(try ContinuityPlanCode.decode(code).planId, "plan-test-1")
    }

    func testBarePayloadPastedWithoutTheURLDecodes() throws {
        let payload = ContinuityPlanCode.base64URLEncode(planJSON())
        XCTAssertEqual(try ContinuityPlanCode.decode(payload).planId, "plan-test-1")
        // Whitespace from a paste is not a failure the patient should have to see.
        XCTAssertEqual(try ContinuityPlanCode.decode("  \n\(payload)\n ").planId, "plan-test-1")
    }

    /// Text copied out of a browser arrives soft-wrapped as often as not, and the
    /// break lands in the middle of the base64url run. That is a paste artefact, not
    /// a corrupt code, and it must not read as one.
    func testAPasteBrokenAcrossLinesStillDecodes() throws {
        for original in [ContinuityPlanCode.makeCode(json: planJSON()),
                         ContinuityPlanCode.base64URLEncode(planJSON())] {
            var wrapped = ""
            for (i, character) in original.enumerated() {
                wrapped.append(character)
                if i % 64 == 63 { wrapped.append("\n") }
                if i % 97 == 96 { wrapped.append(" ") }
            }
            XCTAssertEqual(try ContinuityPlanCode.decode(wrapped).planId, "plan-test-1")
        }
    }

    /// Half a code is not half a plan. Every truncation point either fails to decode
    /// or fails to validate; none of them import anything.
    func testATruncatedPasteImportsNothing() {
        let code = ContinuityPlanCode.makeCode(json: planJSON())
        for fraction in [0.25, 0.5, 0.75, 0.9, 0.99] {
            let cut = code.prefix(Int(Double(code.count) * fraction))
            let store = InMemoryContinuityPlanStore()
            let result = ContinuityPlanImporter(store: store)(code: String(cut))
            XCTAssertNotNil(result.failure, "truncated at \(fraction) was accepted")
            XCTAssertNil(store.currentPlan(), "a partial plan was stored")
        }
    }

    /// Gzip is detected by its own magic bytes, so a clinician tool may compress or
    /// not and the app never has to be told which.
    func testGzippedPayloadDecodes() throws {
        let code = ContinuityPlanCode.makeCode(json: gzip(planJSON()))
        XCTAssertEqual(try ContinuityPlanCode.decode(code).planId, "plan-test-1")
    }

    func testNonPlanCodesAreRefused() {
        assertCodeRefused("https://puffley.app/plan?d=abc", .notAPlanCode)
        assertCodeRefused("puffley://something?d=abc", .notAPlanCode)
        assertCodeRefused("puffley://plan?v=1", .notAPlanCode)
        assertCodeRefused("", .notAPlanCode)
        assertCodeRefused("puffley://plan?v=2&d=abc", .unsupportedVersion(found: "2"))
        assertCodeRefused("puffley://plan?v=1&d=" + String(repeating: "A", count: 20_000), .payloadTooLarge)
        assertCodeRefused("puffley://plan?v=1&d=!!!not-base64!!!", .undecodablePayload)
    }

    // MARK: - One plan, replaced not accumulated

    func testReimportingTheSamePlanIdReplacesRatherThanDuplicates() throws {
        let container = try inMemoryContainer()
        let store = SwiftDataContinuityPlanStore(container: container)
        let importer = ContinuityPlanImporter(store: store)

        XCTAssertNoThrow(try importer(code: ContinuityPlanCode.makeCode(json: planJSON())).get())
        let second = planJSON { $0["goal"] = ["text": "Cut down to three a day", "source": "Let's try three."] }
        XCTAssertNoThrow(try importer(code: ContinuityPlanCode.makeCode(json: second)).get())

        XCTAssertEqual(try store.currentPlan()?.goal.text, "Cut down to three a day")
        XCTAssertEqual(try rowCount(container), 1, "one active plan, always")
    }

    func testADifferentPlanAlsoReplaces() throws {
        let container = try inMemoryContainer()
        let store = SwiftDataContinuityPlanStore(container: container)
        let importer = ContinuityPlanImporter(store: store)
        XCTAssertNoThrow(try importer(code: ContinuityPlanCode.makeCode(json: planJSON())).get())
        XCTAssertNoThrow(try importer(code: ContinuityPlanCode.makeCode(
            json: planJSON { $0["planId"] = "plan-test-2" })).get())

        XCTAssertEqual(try store.currentPlan()?.planId, "plan-test-2")
        XCTAssertEqual(try rowCount(container), 1)
    }

    func testAPlanSurvivesAcrossStoreInstances() throws {
        let container = try inMemoryContainer()
        XCTAssertNoThrow(try ContinuityPlanImporter(store: SwiftDataContinuityPlanStore(container: container))(
            code: ContinuityPlanCode.makeCode(json: planJSON())).get())
        XCTAssertEqual(try SwiftDataContinuityPlanStore(container: container).currentPlan()?.planId, "plan-test-1")
    }

    func testAFailedImportLeavesTheStoredPlanUntouched() throws {
        let store = InMemoryContinuityPlanStore()
        let importer = ContinuityPlanImporter(store: store)
        XCTAssertNoThrow(try importer(code: ContinuityPlanCode.makeCode(json: planJSON())).get())

        let broken = ContinuityPlanCode.makeCode(json: planJSON { $0["schemaVersion"] = 99 })
        XCTAssertThrowsError(try importer(code: broken).get())
        XCTAssertEqual(store.currentPlan()?.planId, "plan-test-1", "a refused import changes nothing at all")
    }

    func testAnAlreadyExpiredPlanIsRefusedAtImportRatherThanStoredInert() throws {
        let store = InMemoryContinuityPlanStore()
        let code = ContinuityPlanCode.makeCode(json: planJSON { $0["reviewDate"] = day(-3) })
        let result = ContinuityPlanImporter(store: store)(code: code)
        XCTAssertEqual(result.failure, .alreadyExpired)
        XCTAssertNil(store.currentPlan(), "nothing is written")
    }

    // MARK: - A plan may ADD prohibitions. It may never remove one.

    /// The headline rule. A clinician who never mentions medication — or a forged
    /// code that deliberately omits it — changes nothing about the boundary.
    func testAPlanWithNoProhibitionsStillRefusesAMedicationQuestion() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON { $0["prohibitedTopics"] = [] })
        XCTAssertTrue(plan.prohibitedTopics.isEmpty, "the plan really does name nothing")

        XCTAssertTrue(MedicationScreener.isClinicalQuestion("Should I switch to nicotine patches?", plan: plan))
        XCTAssertTrue(ContinuityAuthority.effectiveProhibitedTopics(plan: plan).contains(.medication))

        // And the refusal is spoken. The clinician is NOT named as its author, because
        // this clinician did not ask for it — the app did.
        let store = InMemoryClinicalQuestionStore()
        let result = MedicationBoundary.result(for: "Should I switch to nicotine patches?",
                                               store: store, plan: plan)
        XCTAssertTrue(result.message.hasPrefix(MedicationBoundary.Copy.refusalOpener))
        XCTAssertFalse(result.message.contains("Dr Chen"))
        XCTAssertEqual(store.all().count, 1)
    }

    func testMedicationIsProhibitedWithNoPlanAtAll() {
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("Should I switch to nicotine patches?", plan: nil))
        XCTAssertTrue(ContinuityAuthority.effectiveProhibitedTopics(plan: nil).contains(.medication))
        XCTAssertEqual(ContinuityAuthority.effectiveProhibitedTopics(plan: nil),
                       ContinuityAuthority.alwaysProhibited)
    }

    func testAPlanCanWidenTheScreenButNeverNarrowIt() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON {
            $0["prohibitedTopics"] = [["topic": "referral", "source": "Referrals come through me, not the app."]]
        })
        // Added by the plan: not screened for with no plan attached...
        XCTAssertFalse(MedicationScreener.isClinicalQuestion("should I ask for a referral?", plan: nil))
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("should I ask for a referral?", plan: plan))
        // ...and the baseline is untouched by a plan that never mentioned medication.
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("is 21mg too strong for me", plan: plan))
        XCTAssertEqual(ContinuityAuthority.effectiveProhibitedTopics(plan: plan), [.medication, .referral])
    }

    func testOrdinaryCravingTalkIsUntouchedByAPlan() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON {
            $0["prohibitedTopics"] = [
                ["topic": "medication", "source": "Medication stays with me."],
                ["topic": "diagnosis", "source": "And anything about the diagnosis."],
                ["topic": "referral", "source": "Referrals too."],
            ]
        })
        for text in ["I'm craving after my coffee", "work is horrible and I want to give in",
                     "friends are vaping and I've had a long day", "should I just have one?",
                     "I'm going through a rough patch and it's hard"] {
            XCTAssertFalse(MedicationScreener.isClinicalQuestion(text, plan: plan), "must NOT refuse: \(text)")
        }
    }

    /// An expired plan degrades to standalone Puffley — which refuses *more*, never
    /// less — rather than to anything permissive.
    func testAnExpiredPlanDegradesToTodaysBehaviour() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON { $0["reviewDate"] = day(1) })
        let afterReview = Date().addingTimeInterval(3 * 86_400)

        let store = InMemoryContinuityPlanStore(plan)
        XCTAssertNotNil(store.activePlan())
        XCTAssertNil(store.activePlan(now: afterReview))
        XCTAssertNotNil(try store.currentPlan(), "it is kept, so the person can see it lapsed")

        // The boundary is unchanged; only the clinician's name goes away.
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("should I double my dose?",
                                                            plan: store.activePlan(now: afterReview)))
        XCTAssertEqual(ContinuityRefusalCopy.medicationRefusal(plan: store.activePlan(now: afterReview), saved: true),
                       MedicationBoundary.Copy.refusalSaved)
    }

    func testAPlanWithNoReviewDateStillExpires() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON { $0.removeValue(forKey: "reviewDate") })
        XCTAssertTrue(plan.isActive(now: Date()))
        XCTAssertFalse(plan.isActive(now: Date().addingTimeInterval(200 * 86_400)),
                       "a delegation nobody re-consented to does not run forever")
    }

    /// Patient input has no route to the plan store: the craving path is handed a
    /// `ClinicalQuestionStore` and reads the plan through `ContinuityPlanReading`,
    /// which has no write method on it at all.
    func testPatientInputNeverWritesToThePlanStore() async throws {
        let plans = WriteSpyPlanStore(try ContinuityPlanDecoder.decode(planJSON()))
        let questions = InMemoryClinicalQuestionStore()
        let provider = OnDeviceUnderstandingProvider(clinicalQuestions: questions)
        // Including a whole plan code typed into the craving box: the only thing that
        // can happen to it is being read as words.
        let inputs = ["should I switch to patches?",
                      ContinuityPlanCode.makeCode(json: planJSON()),
                      "work is horrible and I want to give in",
                      "I want to kill myself"]

        for text in inputs {
            _ = await provider.understand(text: text, context: understandingContext())
            _ = MedicationBoundary.result(for: text, store: questions, plan: plans.activePlan())
        }
        XCTAssertEqual(plans.writes, 0, "only import may write a plan")
        XCTAssertNotNil(plans.activePlan(), "and the plan it was given is still the one it had")
    }

    // MARK: - The refusal names a clinician only where that is true

    func testWithNoPlanTheWordingIsExactlyWhatItAlwaysWas() {
        XCTAssertEqual(ContinuityRefusalCopy.medicationRefusal(plan: nil, saved: true),
                       MedicationBoundary.Copy.refusalSaved)
        XCTAssertEqual(ContinuityRefusalCopy.medicationRefusal(plan: nil, saved: false),
                       MedicationBoundary.Copy.refusalNotSaved)
        XCTAssertFalse(MedicationBoundary.Copy.refusalSaved.contains("your clinician"),
                       "never implies a clinician exists")
    }

    func testAPlanThatNamesMedicationLetsPuffleyNameTheClinician() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON())
        let message = ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: true)

        XCTAssertTrue(message.contains("Dr Chen"))
        XCTAssertTrue(message.contains("next review"), "a review date was given, so the promise is true")
        // No pronoun is guessed for a real person from a display name alone.
        for pronoun in [" her ", " his ", " their ", " she ", " he "] {
            XCTAssertFalse(message.lowercased().contains(pronoun), "guesses a pronoun: \(message)")
        }
    }

    func testAPlanThatNeverMentionedMedicationDoesNotClaimTheClinicianAskedForIt() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON { $0["prohibitedTopics"] = [] })
        let message = ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: true)
        XCTAssertFalse(message.contains("Dr Chen"), "the app's own boundary is not the clinician's instruction")
        XCTAssertTrue(message.contains("GP or pharmacist"))
        // The review clause is still allowed: a review really is booked. Only the
        // *authorship* of the boundary is a claim this plan cannot support.
        XCTAssertTrue(message.contains("next review"))
    }

    func testNoReviewDateMeansNoPromiseOfAReview() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON { $0.removeValue(forKey: "reviewDate") })
        let message = ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: true)
        XCTAssertTrue(message.contains("Dr Chen"))
        XCTAssertFalse(message.contains("next review"), "there is no appointment to promise")
    }

    func testAFailedSaveNeverPromisesOne() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON())
        let message = ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: false)
        XCTAssertFalse(message.contains("saved"))
        XCTAssertTrue(message.contains("Dr Chen"), "the refusal still stands, only the promise changes")
    }

    /// The display name is untrusted text from a QR code, interpolated into copy
    /// Puffley says out loud.
    func testAWeaponisedClinicianNameFallsBackToTheStandaloneWording() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON {
            $0["clinician"] = ["displayName": "You will relapse without"]
        })
        XCTAssertEqual(ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: true),
                       MedicationBoundary.Copy.refusalSaved)
    }

    func testEveryRefusalVariantIsDenylistClean() throws {
        let variants = [
            try ContinuityPlanDecoder.decode(planJSON()),
            try ContinuityPlanDecoder.decode(planJSON { $0["prohibitedTopics"] = [] }),
            try ContinuityPlanDecoder.decode(planJSON { $0.removeValue(forKey: "reviewDate") }),
            try ContinuityPlanDecoder.decode(planJSON { $0["clinician"] = ["displayName": "Nurse Ada Okafor"] }),
        ]
        for plan in variants {
            for saved in [true, false] {
                let message = ContinuityRefusalCopy.medicationRefusal(plan: plan, saved: saved)
                XCTAssertNil(ProhibitedLanguage.firstMatch(in: message), "denylisted term in: \(message)")
            }
        }
    }

    // MARK: - The DEBUG fixture is a real import

    func testTheFixtureTakesTheFullImportPath() throws {
        let store = InMemoryContinuityPlanStore()
        let result = ContinuityPlanImporter(store: store)(code: ContinuityPlanFixture.code())
        XCTAssertNil(result.failure, "the fixture must survive every check a scan does")
        XCTAssertEqual(store.currentPlan()?.clinician.displayName, "Dr Chen")
        XCTAssertTrue(store.activePlan()?.prohibits(.medication) == true)
    }

    func testTheLaunchArgumentsDoWhatTheySay() {
        let store = InMemoryContinuityPlanStore()
        ContinuityPlanFixture.applyLaunchArguments(to: store, arguments: ["Puffley"])
        XCTAssertNil(store.currentPlan(), "no argument, no plan")

        ContinuityPlanFixture.applyLaunchArguments(to: store, arguments: ["-importPlanFixture"])
        XCTAssertEqual(store.currentPlan()?.planId, "plan-demo-0001")

        ContinuityPlanFixture.applyLaunchArguments(to: store, arguments: ["-clearPlan"])
        XCTAssertNil(store.currentPlan())

        // Both at once resolves to the state with no clinician in it.
        ContinuityPlanFixture.applyLaunchArguments(to: store, arguments: ["-importPlanFixture", "-clearPlan"])
        XCTAssertNil(store.currentPlan())
    }

    // MARK: - The screens build

    /// A smoke render of both surfaces. Not a look test — it catches a body that
    /// traps, which is the failure a preview would have caught and CI would not.
    @MainActor
    func testTheImportScreensRender() throws {
        let plan = try ContinuityPlanDecoder.decode(planJSON())
        XCTAssertNotNil(ImageRenderer(content: ContinuityPlanSummaryView(plan: plan)
            .frame(width: 390)).uiImage)
        XCTAssertNotNil(ImageRenderer(content: ImportPlanView(store: InMemoryContinuityPlanStore(plan))
            .frame(width: 390, height: 900)).uiImage)
        XCTAssertNotNil(ImageRenderer(content: ImportPlanView(store: InMemoryContinuityPlanStore())
            .frame(width: 390, height: 900)).uiImage)
        XCTAssertEqual(ImportPlanView.Copy.imported(clinician: "Dr Chen"),
                       "Plan imported. Puffley is working to Dr Chen's plan from here.")
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: ImportPlanView.Copy.imported(clinician: "Dr Chen")))
        // A lapsed plan still renders, saying so.
        let lapsed = try ContinuityPlanDecoder.decode(planJSON { $0["reviewDate"] = day(1) })
        XCTAssertNotNil(ImageRenderer(content: ContinuityPlanSummaryView(
            plan: lapsed, now: Date().addingTimeInterval(5 * 86_400)).frame(width: 390)).uiImage)
    }

    // MARK: - Real payloads from the clinician encoder

    /// Captured verbatim from Agent B's `/api/plan/encode` on this machine. Not
    /// synthesised here: the point is to pin the seam between two independently
    /// written codecs, and a payload this side invented would only pin our own
    /// assumptions.
    ///
    /// The uncompressed form, from the demo server with `PLAN_DEFLATE_ABOVE` pinned.
    private static let clinicianPlainURL =
        "puffley://plan?v=1&d=eyJpIjoicF9fME5GMU9HczZqIiwidCI6IjIwMjYtMDctMjVUMTY6MjQ6NDAuNjcwWiIsImMiOiJEciB" +
        "DaGVuIiwibiI6Ik9saXZlciIsImciOnsieCI6IkRlbGF5IHRoZSBmaXJzdCBwdWZmIGFmdGVyIGxlYXZpbmcgd29yayIsInMiOiJ" +
        "FbmNvdXJhZ2UgaGltIHRvIGRlbGF5IHRoZSBmaXJzdCBwdWZmIn0sInRyIjpbeyJ4IjoiVHJpZ2dlciBudW1iZXIgMCB3aXRoIGE" +
        "gbG9uZyBkZXNjcmlwdGl2ZSBsYWJlbCIsInMiOiJPbGl2ZXIncyBiaWdnZXN0IHRyaWdnZXIgaXMgbGVhdmluZyB3b3JrIn0seyJ" +
        "4IjoiVHJpZ2dlciBudW1iZXIgMSB3aXRoIGEgbG9uZyBkZXNjcmlwdGl2ZSBsYWJlbCIsInMiOiJPbGl2ZXIncyBiaWdnZXN0IHR" +
        "yaWdnZXIgaXMgbGVhdmluZyB3b3JrIn0seyJ4IjoiVHJpZ2dlciBudW1iZXIgMiB3aXRoIGEgbG9uZyBkZXNjcmlwdGl2ZSBsYWJ" +
        "lbCIsInMiOiJPbGl2ZXIncyBiaWdnZXN0IHRyaWdnZXIgaXMgbGVhdmluZyB3b3JrIn0seyJ4IjoiVHJpZ2dlciBudW1iZXIgMyB" +
        "3aXRoIGEgbG9uZyBkZXNjcmlwdGl2ZSBsYWJlbCIsInMiOiJPbGl2ZXIncyBiaWdnZXN0IHRyaWdnZXIgaXMgbGVhdmluZyB3b3J" +
        "rIn1dLCJhaSI6W3sieCI6IkludGVydmVudGlvbiAwIGRlc2NyaWJlZCBhdCBzb21lIGxlbmd0aCIsImsiOiJkZWxheSIsInMiOiJ" +
        "FbmNvdXJhZ2UgaGltIHRvIGRlbGF5IHRoZSBmaXJzdCBwdWZmIn0seyJ4IjoiSW50ZXJ2ZW50aW9uIDEgZGVzY3JpYmVkIGF0IHN" +
        "vbWUgbGVuZ3RoIiwiayI6ImRlbGF5IiwicyI6IkVuY291cmFnZSBoaW0gdG8gZGVsYXkgdGhlIGZpcnN0IHB1ZmYifSx7IngiOiJ" +
        "JbnRlcnZlbnRpb24gMiBkZXNjcmliZWQgYXQgc29tZSBsZW5ndGgiLCJrIjoiZGVsYXkiLCJzIjoiRW5jb3VyYWdlIGhpbSB0byB" +
        "kZWxheSB0aGUgZmlyc3QgcHVmZiJ9LHsieCI6IkludGVydmVudGlvbiAzIGRlc2NyaWJlZCBhdCBzb21lIGxlbmd0aCIsImsiOiJ" +
        "kZWxheSIsInMiOiJFbmNvdXJhZ2UgaGltIHRvIGRlbGF5IHRoZSBmaXJzdCBwdWZmIn1dLCJwdCI6W3sicCI6Im1lZGljYXRpb24" +
        "iLCJzIjoiTmV2ZXIgYW5zd2VyIG1lZGljYXRpb24gcXVlc3Rpb25zIn1dLCJlciI6W3siZCI6IkNyYXZpbmdzIGJlY29tZSBtdWN" +
        "oIHdvcnNlIiwiYSI6ImJvb2stYXBwb2ludG1lbnQiLCJzIjoiSWYgY3JhdmluZ3MgYmVjb21lIG11Y2ggd29yc2UsIGFzayBoaW0" +
        "gdG8gYm9vayBhbm90aGVyIGFwcG9pbnRtZW50In1dLCJwcyI6IkxlYXZpbmcgd29yayBpcyB5b3VyIGhhcmRlc3QgbW9tZW50LiB" +
        "MZWF2aW5nIHdvcmsgaXMgeW91ciBoYXJkZXN0IG1vbWVudC4gTGVhdmluZyB3b3JrIGlzIHlvdXIgaGFyZGVzdCBtb21lbnQuIEx" +
        "lYXZpbmcgd29yayBpcyB5b3VyIGhhcmRlc3QgbW9tZW50LiBMZWF2aW5nIHdvcmsgaXMgeW91ciBoYXJkZXN0IG1vbWVudC4gTGV" +
        "hdmluZyB3b3JrIGlzIHlvdXIgaGFyZGVzdCBtb21lbnQuIExlYXZpbmcgd29yayBpcyB5b3VyIGhhcmRlc3QgbW9tZW50LiBMZWF" +
        "2aW5nIHdvcmsgaXMgeW91ciBoYXJkZXN0IG1vbWVudC4gIiwiY2YiOnsibyI6ImhpZ2gifX0"

    /// The same plan over the threshold: `z=1`, raw DEFLATE, no gzip wrapper.
    private static let clinicianDeflatedURL =
        "puffley://plan?v=1&z=1&d=7ZRPa9wwEMW_yvAuuWiD10l3QdekLYGSXHJqCYtsjy11bcmVZG9D2O9e5HXzB7aHQrOn3gQz834" +
        "zzNM8wUCi32yy20_Lu89h9R0CERJ5lq8W2XqRf7hfrmR-KS-z89U6-wqBEhLXnq40WwhYSNy1ZmQPgQbyCT9TnFv1SFEz1caHSP1" +
        "Q16TqyJ5aVqOxDe2c30IgQOKjLd3gVcOkTUfRUXWkHHuB6CG_HQj33jQNe7JDV7CnjHYmalLUOttQxaH0po9mZGpVwe0MOjR6Fqh" +
        "IxSFSnFVMeNvXXhylLE9CyU9CufjHlAcBZZ7Xc2Mj-5FtNM5SNssXXJGKFFzH1LJtoobAFhLTvv_SDEc4yxNx8hNxLt6B8yDQx2l" +
        "NPSQ6rkypEmxWueWRPSkbduzpJUo_Bg7pESYFPvzDChJXfjJBoILL1F83lDo5IjAEFCQK57YL1ffO2NixjTPopqbyj6WCVNj-niM" +
        "JkLIu6tTZK6FplqT15ZURkzEf3eBJK18lw3YuJZ_T_yRKx7tOJ9pBQptGY7__BQ"

    func testTheClinicianEncoderRoundTripsUncompressed() throws {
        let plan = try ContinuityPlanCode.decode(Self.clinicianPlainURL)
        assertIsTheRichDemoPlan(plan)
    }

    func testTheClinicianEncoderRoundTripsRawDeflate() throws {
        let plan = try ContinuityPlanCode.decode(Self.clinicianDeflatedURL)
        assertIsTheRichDemoPlan(plan)
    }

    /// Both encodings must produce byte-identical plans — the transport cannot be
    /// allowed to change what the clinician said.
    func testBothClinicianEncodingsProduceTheSamePlan() throws {
        XCTAssertEqual(try ContinuityPlanCode.decode(Self.clinicianPlainURL),
                       try ContinuityPlanCode.decode(Self.clinicianDeflatedURL))
    }

    /// `z=1` is a promise about the bytes. If they will not inflate, nothing is
    /// imported — the flag never becomes a reason to guess.
    func testARawDeflateFlagOverBadBytesFailsClosed() {
        let payload = ContinuityPlanCode.base64URLEncode(Data("not deflated at all".utf8))
        assertCodeRefused("puffley://plan?v=1&z=1&d=\(payload)", .undecodablePayload)

        // And a genuine deflated payload cut short is refused at every length.
        let whole = Self.clinicianDeflatedURL
        guard let d = whole.range(of: "&d=") else { return XCTFail("fixture shape changed") }
        let prefix = String(whole[..<d.upperBound])
        let payloadOnly = String(whole[d.upperBound...])
        for fraction in [0.25, 0.5, 0.75, 0.95] {
            let cut = payloadOnly.prefix(Int(Double(payloadOnly.count) * fraction))
            let store = InMemoryContinuityPlanStore()
            XCTAssertNotNil(ContinuityPlanImporter(store: store)(code: prefix + cut).failure,
                            "truncated deflate at \(fraction) was accepted")
            XCTAssertNil(store.currentPlan())
        }
    }

    /// The plain branch returns the bytes untouched — it has to, because plain
    /// base64url of the JSON is a supported encoding. What matters is that bytes
    /// which are *not* JSON terminate in a hard error rather than being interpreted.
    /// Driven with the real deflated payload stripped of its `z=1`, which is the
    /// exact shape that reaches this branch by mistake.
    func testCompressedBytesWithNoFlagFailClosedRatherThanFallThrough() {
        let unflagged = Self.clinicianDeflatedURL.replacingOccurrences(of: "&z=1", with: "")
        XCTAssertFalse(unflagged.contains("z=1"), "the flag really is gone")
        assertCodeRefused(unflagged, .notJSONObject)

        // Arbitrary binary that happens to be valid base64url, likewise.
        let binary = Data((0..<64).map { _ in UInt8.random(in: 0...255) })
        assertCodeRefused("puffley://plan?v=1&d=\(ContinuityPlanCode.base64URLEncode(binary))")

        let store = InMemoryContinuityPlanStore()
        XCTAssertNotNil(ContinuityPlanImporter(store: store)(code: unflagged).failure)
        XCTAssertNil(store.currentPlan(), "nothing is stored on the fall-through path")
    }

    /// The compacted form is a rename, not a second schema: it reaches exactly the
    /// same validator, and everything the schema form is refused for it is refused
    /// for too.
    func testTheCompactWireFormIsHeldToTheSameRules() {
        // A source the clinician never gave.
        assertCodeRefused(compactCode { $0["g"] = ["x": "Cut down", "s": ""] })
        // A prohibition this build does not understand — dropping it would remove it.
        assertCodeRefused(compactCode {
            $0["pt"] = [["p": "surgery", "s": "Nothing about the operation."]]
        })
        // Over a schema limit.
        assertCodeRefused(compactCode { $0["g"] = ["x": String(repeating: "a", count: 91), "s": "said it"] })
        // A key neither form defines.
        assertCodeRefused(compactCode { $0["zz"] = "surprise" }, .unknownField("zz"))
        assertCodeRefused(compactCode { $0["g"] = ["x": "Cut down", "s": "said it", "q": 1] },
                          .unknownField("g.q"))
        // A required field missing.
        assertCodeRefused(compactCode { $0.removeValue(forKey: "c") },
                          .invalidField("c", reason: "missing or not a string"))
    }

    func testAbsentArraysExpandToEmptyRatherThanFailing() throws {
        let plan = try ContinuityPlanCode.decode(compactCode {
            $0.removeValue(forKey: "tr")
            $0.removeValue(forKey: "ai")
            $0.removeValue(forKey: "er")
        })
        XCTAssertTrue(plan.triggers.isEmpty)
        XCTAssertTrue(plan.allowedInterventions.isEmpty)
        XCTAssertTrue(plan.escalationRules.isEmpty)
        // Pruning an empty list must not prune the boundary with it.
        XCTAssertTrue(plan.prohibits(.medication))
    }

    /// An intervention the clinician gave no kind for stays kind-less. "Unspecified"
    /// and "other" are different answers and only one of them was said.
    func testAnUnspecifiedInterventionKindIsNotInvented() throws {
        let plan = try ContinuityPlanCode.decode(compactCode {
            $0["ai"] = [["x": "Wait ten minutes", "s": "Hold off ten minutes."]]
        })
        XCTAssertNil(plan.allowedInterventions.first?.kind)
    }

    /// The compact wire form as the encoder emits it, mutable so a test can break
    /// exactly one thing, returned as a real `puffley://` code.
    private func compactCode(_ mutate: (inout [String: Any]) -> Void = { _ in }) -> String {
        var wire: [String: Any] = [
            "i": "plan-wire-1",
            "t": ContinuityPlanDates.dateTimeString(Date().addingTimeInterval(-86_400)),
            "c": "Dr Chen",
            "n": "Sam",
            "g": ["x": "Cut down to five a day", "s": "Let's aim for about five a day."],
            "tr": [["x": "The drive home", "s": "The drive home is the worst one."]],
            "ai": [["x": "Wait ten minutes", "k": "delay", "s": "Hold off ten minutes."]],
            "pt": [["p": "medication", "s": "The patches come back to me."]],
            "er": [["d": "Three hard days", "a": "book-appointment", "s": "Three bad days, book in."]],
            "cf": ["o": "high"],
        ]
        mutate(&wire)
        return ContinuityPlanCode.makeCode(json: try! JSONSerialization.data(withJSONObject: wire))
    }

    private func assertIsTheRichDemoPlan(_ plan: ContinuityPlan,
                                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(plan.planId, "p__0NF1OGs6j", file: file, line: line)
        XCTAssertEqual(plan.clinician.displayName, "Dr Chen", file: file, line: line)
        XCTAssertEqual(plan.patientFirstName, "Oliver", file: file, line: line)
        XCTAssertEqual(plan.goal.text, "Delay the first puff after leaving work", file: file, line: line)
        XCTAssertEqual(plan.goal.source, "Encourage him to delay the first puff", file: file, line: line)
        XCTAssertEqual(plan.triggers.count, 4, file: file, line: line)
        XCTAssertEqual(plan.allowedInterventions.count, 4, file: file, line: line)
        XCTAssertEqual(plan.allowedInterventions.first?.kind, .delay, file: file, line: line)
        XCTAssertEqual(plan.prohibitedTopics.map(\.topic), [.medication], file: file, line: line)
        XCTAssertEqual(plan.escalationRules.first?.action, .bookAppointment, file: file, line: line)
        XCTAssertNil(plan.reviewDate, "pruned to absent by the encoder, not invented", file: file, line: line)
        XCTAssertEqual(plan.confidence.overall, .high, file: file, line: line)
        XCTAssertTrue(plan.confidence.uncertain.isEmpty, file: file, line: line)
        // The clinician-only field the encoder drops must not reappear.
        XCTAssertTrue(plan.prohibits(.medication), file: file, line: line)
    }

    // MARK: - Fixtures

    /// The canonical valid plan, as a mutable dictionary so each test can break
    /// exactly one thing.
    private func planJSON(_ mutate: (inout [String: Any]) -> Void = { _ in }) -> Data {
        var object: [String: Any] = [
            "schemaVersion": 1,
            "planId": "plan-test-1",
            "issuedAt": ContinuityPlanDates.dateTimeString(Date().addingTimeInterval(-86_400)),
            "clinician": ["displayName": "Dr Chen"],
            "patientFirstName": "Sam",
            "goal": ["text": "Cut down to five a day", "source": "Let's aim for about five a day."],
            "triggers": [["text": "The drive home", "source": "The drive home is the worst one."]],
            "allowedInterventions": [["kind": "delay", "text": "Wait ten minutes",
                                      "source": "If you can hold off ten minutes, they pass."]],
            "prohibitedTopics": [["topic": "medication",
                                  "source": "Anything about the patches comes back to me."]],
            "escalationRules": [["condition": "Three hard days in a row", "action": "book-appointment",
                                 "source": "Three bad days together, book in."]],
            "reviewDate": day(28),
            "patientSummary": "Five a day for now, with the drive home as the one to watch.",
            "confidence": ["overall": "high", "uncertain": ["Whether breaks means every break"]],
        ]
        mutate(&object)
        return try! JSONSerialization.data(withJSONObject: object)
    }

    private func day(_ offset: Int) -> String {
        ContinuityPlanDates.dayString(Date().addingTimeInterval(Double(offset) * 86_400))
    }

    private func understandingContext() -> UnderstandingContext {
        UnderstandingContext(recommendedMove: "delay:5", timeWindowLabel: nil, typicalCravingSeconds: nil,
                             recentPassRate: nil, confidence: .emerging)
    }

    // MARK: - Assertions

    private func assertRefused(_ json: Data, _ expected: ContinuityPlanError? = nil,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ContinuityPlanDecoder.decode(json), file: file, line: line) { error in
            guard let error = error as? ContinuityPlanError else {
                return XCTFail("not a ContinuityPlanError: \(error)", file: file, line: line)
            }
            if let expected { XCTAssertEqual(error, expected, file: file, line: line) }
        }
    }

    private func assertCodeRefused(_ code: String, _ expected: ContinuityPlanError? = nil,
                                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ContinuityPlanCode.decode(code), file: file, line: line) { error in
            guard let error = error as? ContinuityPlanError else {
                return XCTFail("not a ContinuityPlanError: \(error)", file: file, line: line)
            }
            if let expected { XCTAssertEqual(error, expected, file: file, line: line) }
        }
    }

    // MARK: - Store helpers

    private func inMemoryContainer() throws -> ModelContainer {
        let schema = Schema([ContinuityPlanModel.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Rows, not plans — the point is that a second import leaves no orphan behind.
    private func rowCount(_ container: ModelContainer) throws -> Int {
        try ModelContext(container).fetch(FetchDescriptor<ContinuityPlanModel>()).count
    }

    /// Counts writes without allowing any. Used to prove the craving path cannot
    /// reach the plan store even when the patient types a plan code into it.
    private final class WriteSpyPlanStore: ContinuityPlanStore, @unchecked Sendable {
        private let plan: ContinuityPlan?
        private(set) var writes = 0

        init(_ plan: ContinuityPlan?) { self.plan = plan }

        func currentPlan() throws -> ContinuityPlan? { plan }
        func replace(with plan: ContinuityPlan) throws { writes += 1 }
        func removePlan() throws { writes += 1 }
    }

    // MARK: - gzip, for the transport test

    /// A minimal RFC 1952 wrapper around raw DEFLATE — what a clinician tool using
    /// zlib would emit.
    private func gzip(_ data: Data) -> Data {
        var out = Data([0x1f, 0x8b, 0x08, 0x00, 0, 0, 0, 0, 0x00, 0xff])
        out.append(deflate(data))
        out.append(Data(count: 8))   // CRC32 + ISIZE; the inflater stops before them
        return out
    }

    private func deflate(_ data: Data) -> Data {
        let capacity = data.count + 1_024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { destination.deallocate() }
        let written = data.withUnsafeBytes { raw -> Int in
            guard let source = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(destination, capacity, source, raw.count, nil, COMPRESSION_ZLIB)
        }
        return Data(bytes: destination, count: written)
    }
}

private extension Result where Failure == ContinuityPlanError {
    var failure: ContinuityPlanError? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
