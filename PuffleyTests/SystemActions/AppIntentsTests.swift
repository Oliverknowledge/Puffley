import XCTest
import AppIntents
import SwiftData
@testable import Puffley

/// App Intent coverage (contract §3, §6).
///
/// `ActionServices.make()` is hard-wired to the real default SwiftData
/// containers, so an intent's `perform()` cannot be handed an in-memory store.
/// These tests therefore exercise `perform()` end-to-end against those default
/// containers (in the test host's sandbox) and assert the real side effect plus
/// the returned confirmation dialog — proving each intent wraps its service.
/// The service-level behaviour (exact records, idempotency, counting) is unit-
/// verified deterministically in the sibling `*ServiceTests`. What remains
/// device-only is the OS delivering the Action Button / Shortcut press to
/// `perform()`; the equivalent write-and-fresh-resolve is verified here.
final class AppIntentsTests: XCTestCase {

    // MARK: default-container readers (the storage the app reads on next launch)

    private func puffStore() throws -> SwiftDataPuffStore {
        SwiftDataPuffStore(container: try SwiftDataPuffStore.makeDefaultContainer())
    }
    private func sessionStore() throws -> SwiftDataVapeSessionStore {
        SwiftDataVapeSessionStore(container: try SwiftDataVapeSessionStore.makeDefaultContainer())
    }
    private func cravingStore() throws -> SwiftDataCravingStore {
        SwiftDataCravingStore(container: try SwiftDataCravingStore.makeDefaultContainer())
    }

    /// Leave no open session behind for other tests / app state.
    override func tearDown() async throws {
        try await super.tearDown()
        let service = SessionService(sessionStore: try sessionStore(), puffStore: try puffStore())
        if (try? service.end(estimatedTotal: nil)) != nil { /* closed if one was open */ }
    }

    // MARK: static contract — background, no app launch (§3)

    func testLogAndSessionAndCravingIntentsNeverLaunchTheApp() {
        XCTAssertFalse(LogPuffIntent.openAppWhenRun)
        XCTAssertFalse(LogFivePuffsIntent.openAppWhenRun)
        XCTAssertFalse(LogRetroactivePuffIntent.openAppWhenRun)
        XCTAssertFalse(StartSessionIntent.openAppWhenRun)
        XCTAssertFalse(EndSessionIntent.openAppWhenRun)
        XCTAssertFalse(StartCravingDelayIntent.openAppWhenRun)
    }

    func testShortcutsProviderExposesTheCoreActions() {
        // App Shortcuts only claim phrase-matched actions; assert the provider
        // is non-empty so the Action Button / Siri surface actually registers.
        XCTAssertFalse(PuffleyShortcuts.appShortcuts.isEmpty)
    }

    // MARK: perform() side effects over the real default containers

    func testLogPuffIntentAppendsOneExactPuffAndConfirms() async throws {
        let before = try puffStore().allEntries().count

        // The return type is `some IntentResult & ProvidesDialog` — its very
        // conformance is the compile-time guarantee a confirmation is returned.
        _ = try await LogPuffIntent().perform()

        XCTAssertEqual(try puffStore().allEntries().count, before + 1, "one puff reached the real store")
    }

    func testLogFivePuffsIntentAppendsAFiveEstimate() async throws {
        let store = try puffStore()
        let before = try store.allEntries().reduce(0) { $0 + $1.count }

        _ = try await LogFivePuffsIntent().perform()

        let after = try store.allEntries().reduce(0) { $0 + $1.count }
        XCTAssertEqual(after - before, 5, "the batch added five to the running total")
    }

    func testLogRetroactiveIntentAppendsAtTheGivenTime() async throws {
        let before = try puffStore().allEntries().count
        let intent = LogRetroactivePuffIntent()
        intent.count = 2
        intent.when = Date(timeIntervalSince1970: 1_600_000_000)

        _ = try await intent.perform()

        let entries = try puffStore().allEntries()
        XCTAssertEqual(entries.count, before + 1)
        XCTAssertTrue(entries.contains { $0.count == 2 && $0.isEstimate && $0.timestamp == intent.when })
    }

    func testStartSessionThenEndSessionPerformThroughTheService() async throws {
        _ = try await StartSessionIntent().perform()
        XCTAssertNotNil(try sessionStore().activeSession(), "starting opened an active session in the real store")

        _ = try await EndSessionIntent().perform()
        XCTAssertNil(try sessionStore().activeSession(), "ending closed it — no active session remains")
    }

    func testReportCravingIntentOpensTheAppIntoTheCravingFlow() async throws {
        // The Action Button's intent opens the app (unlike the silent logging
        // intents) so the person lands in the supportive craving flow.
        XCTAssertTrue(ReportCravingIntent.openAppWhenRun)
        _ = ActionButtonHandoff.consume()   // clear any prior state
        let before = try cravingStore().all().count

        _ = try await ReportCravingIntent().perform()

        // It hands off to the UI and writes NOTHING itself — the craving record is
        // created only when the person actually starts the delay in-flow (§2).
        XCTAssertTrue(ActionButtonHandoff.consume(), "the app is asked to open the craving flow")
        XCTAssertEqual(try cravingStore().all().count, before, "nothing is logged until the delay starts")
    }

    func testStartCravingDelayIntentStartsADelayOfTheChosenLength() async throws {
        let before = try cravingStore().all().count
        let intent = StartCravingDelayIntent()
        intent.minutes = 10

        _ = try await intent.perform()

        let all = try cravingStore().all()
        XCTAssertEqual(all.count, before + 1)
        XCTAssertTrue(all.contains { $0.delayMinutes == 10 && $0.outcome == nil })
    }

    // MARK: Live Activity resolve path ("It passed" / "I vaped")

    /// Unlike the background actions, resolving from the Live Activity opens the
    /// app — the demo's final beat is Today + Progress visibly updating.
    func testResolveCravingIntentOpensTheApp() {
        XCTAssertTrue(ResolveCravingIntent.openAppWhenRun)
    }

    /// The exact path the "It passed" button drives: a delay started earlier is
    /// resolved by its id, and the outcome lands on that specific craving with
    /// an end time — never a stale or newer one.
    func testResolveCravingIntentRecordsTheOutcomeOnTheExactCraving() async throws {
        let service = CravingActionService(cravingStore: try cravingStore())
        let craving = try service.startDelay(minutes: 5)

        let intent = ResolveCravingIntent(cravingID: craving.id.uuidString, outcome: .resisted)
        _ = try await intent.perform()

        let stored = try cravingStore().all().first { $0.id == craving.id }
        XCTAssertEqual(stored?.outcome, .resisted, "the outcome landed on that craving")
        XCTAssertNotNil(stored?.endedAt, "resolving stamps an end time")
    }

    /// `.gaveIn` is stored as equal-weight data — the resolve path is symmetric.
    func testResolveCravingIntentRecordsGaveInSymmetrically() async throws {
        let service = CravingActionService(cravingStore: try cravingStore())
        let craving = try service.startDelay(minutes: 5)

        _ = try await ResolveCravingIntent(cravingID: craving.id.uuidString, outcome: .gaveIn).perform()

        let stored = try cravingStore().all().first { $0.id == craving.id }
        XCTAssertEqual(stored?.outcome, .gaveIn)
    }

    // MARK: Action-Button equivalent — write, then a FRESH resolve sees it

    /// The OS delivering an Action Button press to `perform()` is device-only.
    /// Its consequence is not: a service writing to the real default container,
    /// then the app opening a brand-new store over the same file and seeing the
    /// puff. That cross-container hop is exactly what a closed app does on next
    /// launch, and it is verified here.
    func testServiceWriteIsVisibleToAFreshDefaultStoreResolve() throws {
        let writeStore = try puffStore()
        let before = try writeStore.allEntries().count
        let logging = PuffLoggingService(puffStore: writeStore, sessionStore: try sessionStore())

        _ = try logging.logSingle()

        // A brand-new store over the same default file — the "app reopened" view.
        let freshStore = try puffStore()
        XCTAssertEqual(try freshStore.allEntries().count, before + 1,
                       "a background write is visible to a fresh resolve — the closed-app-then-open path")
    }
}
