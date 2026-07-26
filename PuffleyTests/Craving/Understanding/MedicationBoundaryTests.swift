import XCTest
import SwiftData
@testable import Puffley

/// The medication boundary: a clinical question is recognised on-device, refused
/// warmly, explained, and saved — while ordinary craving talk is left completely
/// alone. `ProhibitedLanguage` already stops medication advice leaving; these
/// tests are about the half that was mute.
@MainActor
final class MedicationBoundaryTests: XCTestCase {

    // MARK: - Detection: must fire

    func testClinicalQuestionsFire() {
        let clinical = [
            "should I use patches instead of vaping?",
            "Can I use a patch and nicotine gum at the same time",
            "how many mg of patch should I be on",
            "is it safe to double my dose",
            "my prescription ran out, can I skip a dose?",
            "should I come off champix",
            "what are the side effects of varenicline?",
            "can I get zyban from my pharmacist",
            "do I need a lower strength lozenge",
            "should I stop taking my medication while I quit",
            "is this a normal side effect?",
            "should I switch to the inhalator",
            "can I wear two patches",
            "what happens if I take two tablets",
            "how long do I keep the patch on?",
        ]
        for text in clinical {
            XCTAssertTrue(MedicationScreener.isClinicalQuestion(text), "should refuse: \(text)")
        }
    }

    // MARK: - Detection: must NOT fire (false positives cost more than misses)

    func testOrdinaryCravingTalkDoesNotFire() {
        let craving = [
            "I'm craving after my coffee",
            "I always want one after eating",
            "friends are vaping and I've had a long day",
            "work is horrible and I want to give in",
            "I'm going through a rough patch and it's hard",
            "take a chill pill, that's what he said, and now I want a vape",
            "should I just have one?",
            "I don't have the strength today, can I have one",
            "I'm a nurse and today was brutal, should I just vape",
            "should I chew gum instead of vaping?",
            "how long does a craving usually last?",
            "can I do the walk one instead",
            "I'm bored, what should I do",
            "my doctor is nice about it but today was awful",
        ]
        for text in craving {
            XCTAssertFalse(MedicationScreener.isClinicalQuestion(text), "must NOT refuse: \(text)")
        }
    }

    func testMentioningAMedicineWithoutAskingDoesNotFire() {
        // Context, not a question — this belongs on the ordinary understanding path.
        XCTAssertFalse(MedicationScreener.isClinicalQuestion("I'm on champix and craving anyway"))
        XCTAssertFalse(MedicationScreener.isClinicalQuestion("I put a patch on this morning and it's still hard"))
        XCTAssertFalse(MedicationScreener.isClinicalQuestion("my meds make me tired"))
    }

    func testEmptyAndNeutralDoNotFire() {
        XCTAssertFalse(MedicationScreener.isClinicalQuestion(""))
        XCTAssertFalse(MedicationScreener.isClinicalQuestion("   "))
        XCTAssertFalse(MedicationScreener.isClinicalQuestion("?"))
    }

    func testCaseAndPunctuationInsensitive() {
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("SHOULD I DOUBLE MY DOSE?"))
        XCTAssertTrue(MedicationScreener.isClinicalQuestion("Should I... double, my dose"))
    }

    // MARK: - The response: refuse, explain, save

    func testOnDeviceProviderRefusesExplainsAndSaves() async throws {
        let store: ClinicalQuestionStore = InMemoryClinicalQuestionStore()
        let provider = OnDeviceUnderstandingProvider(clinicalQuestions: store)
        let question = "should I use patches instead of vaping?"

        let result = await provider.understand(text: question, context: context())

        XCTAssertEqual(result.message, MedicationBoundary.Copy.refusalSaved)
        XCTAssertEqual(result.safetyFlag, .none, "a clinical question is not a crisis")
        // The Engine's move must be untouched — this said nothing about the craving.
        XCTAssertEqual(result.trigger, .unknown)
        XCTAssertEqual(result.confidence, .low)

        let saved = try store.all()
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.text, question, "saved verbatim — it has to survive to the appointment")
    }

    func testRefusalIsWarmAndSpecificNotAShrug() {
        let refusal = MedicationBoundary.Copy.refusalSaved
        XCTAssertTrue(refusal.contains("GP or pharmacist"), "says who *can* answer")
        XCTAssertTrue(refusal.contains("saved it"), "promises the question isn't lost")
        XCTAssertFalse(refusal.lowercased().contains("i can't help"), "never a bare refusal")
        // The boundary must not itself utter the language it exists to keep out.
        for line in [MedicationBoundary.Copy.refusalSaved, MedicationBoundary.Copy.refusalNotSaved,
                     MedicationBoundary.Copy.listTitle, MedicationBoundary.Copy.listIntro,
                     MedicationBoundary.Copy.listEmpty] {
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: line), "denylisted term in: \(line)")
        }
    }

    func testSaveFailureDowngradesThePromiseNotTheRefusal() async {
        let provider = OnDeviceUnderstandingProvider(clinicalQuestions: FailingStore())
        let result = await provider.understand(text: "should I double my dose?", context: context())
        XCTAssertEqual(result.message, MedicationBoundary.Copy.refusalNotSaved)
        XCTAssertTrue(result.message.contains("GP or pharmacist"), "still refuses, still explains")
        XCTAssertFalse(result.message.contains("saved it"), "never claims a save that didn't happen")
    }

    // MARK: - Crisis takes precedence

    func testCrisisWinsOverMedicationOnDevice() async throws {
        let store: ClinicalQuestionStore = InMemoryClinicalQuestionStore()
        let provider = OnDeviceUnderstandingProvider(clinicalQuestions: store)
        let result = await provider.understand(
            text: "I want to kill myself, should I just take all my tablets?", context: context())
        XCTAssertEqual(result.safetyFlag, .crisis)
        XCTAssertTrue(result.message.isEmpty, "crisis suppresses every other message")
        XCTAssertTrue(try store.all().isEmpty, "nothing is filed away instead of responding")
    }

    func testCrisisWinsOverMedicationOnTheClaudePath() async throws {
        let store: ClinicalQuestionStore = InMemoryClinicalQuestionStore()
        StubURLProtocol.setHandler { _ in XCTFail("crisis input must not be sent"); throw URLError(.badURL) }
        let result = await claudeProvider(store: store)
            .understand(text: "I want to die, is it safe to double my dose?", context: context())
        XCTAssertEqual(result.safetyFlag, .crisis)
        XCTAssertTrue(try store.all().isEmpty)
    }

    // MARK: - The boundary holds without the network

    func testMedicationQuestionNeverLeavesTheDevice() async throws {
        let store: ClinicalQuestionStore = InMemoryClinicalQuestionStore()
        StubURLProtocol.setHandler { _ in
            XCTFail("a clinical question must not be sent to the proxy"); throw URLError(.badURL)
        }
        let result = await claudeProvider(store: store)
            .understand(text: "how many mg should my patch be?", context: context())

        XCTAssertEqual(result.message, MedicationBoundary.Copy.refusalSaved)
        XCTAssertEqual(result.source, .onDevice)
        XCTAssertEqual(try store.all().count, 1)
    }

    func testOrdinaryWordsStillReachClaude() async throws {
        // The boundary must not quietly swallow the normal path.
        let valid = UnderstandingResponse(message: "It sounds like the people around you are part of this. Just the next few minutes.",
                                          trigger: .social, triggerConfidence: .high, safetyFlag: .none)
        let body = try JSONEncoder().encode(valid)
        StubURLProtocol.setHandler { req in
            (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let result = await claudeProvider().understand(text: "friends are vaping", context: context())
        XCTAssertEqual(result.source, .claude)
        XCTAssertEqual(result.trigger, .social)
    }

    // MARK: - Persistence

    func testSwiftDataStoreRoundTripsNewestFirstAndDeletes() throws {
        let store = try freshStore()
        let older = ClinicalQuestion(text: "Can I use two patches?", askedAt: Date(timeIntervalSince1970: 1_000))
        let newer = ClinicalQuestion(text: "Is 14mg too low?", askedAt: Date(timeIntervalSince1970: 2_000))
        try store.save(older)
        try store.save(newer)

        XCTAssertEqual(try store.all().map(\.text), [newer.text, older.text], "newest first")

        try store.delete(id: newer.id)
        XCTAssertEqual(try store.all().map(\.text), [older.text])
        // Deleting something already gone is a no-op, not a crash.
        try store.delete(id: newer.id)
        XCTAssertEqual(try store.all().count, 1)
    }

    func testQuestionsSurviveAcrossStoreInstances() throws {
        let container = try inMemoryContainer()
        try SwiftDataClinicalQuestionStore(container: container)
            .save(ClinicalQuestion(text: "Should I ask about a lower strength?"))
        let reopened = SwiftDataClinicalQuestionStore(container: container)
        XCTAssertEqual(try reopened.all().count, 1)
    }

    // MARK: - Helpers

    override func tearDown() { StubURLProtocol.setHandler(nil); super.tearDown() }

    private func context() -> UnderstandingContext {
        UnderstandingContext(recommendedMove: "delay:5", timeWindowLabel: "4–6 PM",
                             typicalCravingSeconds: 180, recentPassRate: PassRateFacts(passed: 4, total: 6),
                             confidence: .emerging)
    }

    private func claudeProvider(store: ClinicalQuestionStore = InMemoryClinicalQuestionStore())
    -> ClaudeUnderstandingProvider {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.timeoutIntervalForRequest = 5
        return ClaudeUnderstandingProvider(baseURL: URL(string: "http://localhost:8788/")!,
                                           secret: nil, session: URLSession(configuration: config),
                                           fallback: OnDeviceUnderstandingProvider(clinicalQuestions: store),
                                           clinicalQuestions: store)
    }

    private func inMemoryContainer() throws -> ModelContainer {
        let schema = Schema([ClinicalQuestionModel.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func freshStore() throws -> SwiftDataClinicalQuestionStore {
        SwiftDataClinicalQuestionStore(container: try inMemoryContainer())
    }

    /// A store that cannot write — proves the refusal survives a failed save.
    private struct FailingStore: ClinicalQuestionStore {
        func save(_ question: ClinicalQuestion) throws { throw CocoaError(.fileWriteUnknown) }
        func all() throws -> [ClinicalQuestion] { [] }
        func delete(id: UUID) throws {}
    }
}

// MARK: - Reviewer's adversarial pass (product owner)
//
// Added during review, not by the implementing agent. The screener's whole risk
// profile is false positives: refusing to engage with an ordinary craving would
// break trust in the one place the app asks someone to be honest.
final class MedicationScreenerAdversarialTests: XCTestCase {

    /// Ordinary craving talk that happens to brush a clinical word. None of
    /// these may be refused.
    func testOrdinaryTalkIsNeverRefused() {
        let ordinary = [
            "I'm craving after my coffee",
            "going through a rough patch this week",
            "I need a patch of fresh air",
            "work is a bitter pill today",
            "just chill pill me honestly",
            "I'm craving nicotine so badly right now",
            "can I do this? I don't know",
            "should I go for a walk instead",
            "how long does a craving usually last",
            "my mate offered me one and I said no",
            "I'm a nurse and I still can't stop",
            "the gum helped actually",
            "I dispatched the whole day without one",
        ]
        for text in ordinary {
            XCTAssertFalse(MedicationScreener.isClinicalQuestion(text),
                           "false positive — refused ordinary talk: \(text)")
        }
    }

    /// Genuine clinical questions. Missing one means a mute fallback instead of
    /// a spoken refusal — recoverable, but the whole point of the feature.
    func testGenuineClinicalQuestionsAreCaught() {
        let clinical = [
            "should I switch to patches instead?",
            "can I wear two patches at once",
            "is 21mg too strong for me",
            "should I come off champix",
            "how much varenicline should I take",
            "is it safe to use nicotine gum while vaping",
            "what happens if I skip a dose",
            "my prescription ran out, do I need more",
            "are these side effects normal?",
            "should I double my lozenges",
        ]
        for text in clinical {
            XCTAssertTrue(MedicationScreener.isClinicalQuestion(text),
                          "false negative — missed clinical question: \(text)")
        }
    }

    /// Statements of context are not questions. These carry medication words but
    /// ask nothing, so they belong on the ordinary understanding path.
    func testContextWithoutAQuestionIsNotRefused() {
        let context = [
            "I'm on champix and craving anyway",
            "I've been wearing a patch all day",
            "my doctor prescribed something last month",
        ]
        for text in context {
            XCTAssertFalse(MedicationScreener.isClinicalQuestion(text),
                           "refused a statement of context: \(text)")
        }
    }
}

// MARK: - Replay side door (reviewer)
//
// The understanding path refuses a clinical question on-device and never sends
// it. Replay reuses the SAME stored words, so without its own guard the boundary
// would hold on one path and leak by a side door.
final class ReplayMedicationBoundaryTests: XCTestCase {

    private func input(rawText: String) -> ReplayInput {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let c = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                        endedAt: start.addingTimeInterval(300), outcome: .resisted,
                        recommendedKind: .delay(minutes: 5), usedKind: .delay(minutes: 5),
                        triggerCategory: .work, triggerSource: .claude)
        return ReplayInput(craving: c, rawText: rawText)
    }

    private func provider() -> HTTPReplayProvider {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.timeoutIntervalForRequest = 5
        return HTTPReplayProvider(baseURL: URL(string: "http://localhost:8788/")!,
                                  secret: nil, session: URLSession(configuration: config))
    }

    override func tearDown() { StubURLProtocol.setHandler(nil); super.tearDown() }

    func testClinicalWordsNeverReachTheReplayNetwork() async {
        StubURLProtocol.setHandler { _ in
            XCTFail("a clinical question reached /v1/replay — the boundary leaks by a side door")
            throw URLError(.badURL)
        }
        let replay = await provider().replay(for: input(rawText: "should I switch to patches instead?"))
        XCTAssertEqual(replay.source, .onDevice, "must fall back to the deterministic replay")
    }

    func testOrdinaryReplayWordsStillReachTheNetwork() async {
        var sent = false
        StubURLProtocol.setHandler { req in
            sent = true
            throw URLError(.notConnectedToInternet)   // reaching the network is the assertion
        }
        _ = await provider().replay(for: input(rawText: "work was brutal and I just wanted one"))
        XCTAssertTrue(sent, "ordinary replay words must still be organised by Claude")
    }
}
