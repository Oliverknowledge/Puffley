import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// The prepared-action follow-through capture (personal-patterns contract §2, §5,
/// P5). These screens carry no `ScrollView` at the sizes measured, so — like
/// `CravingOverflowRegressionTests` — a detached `UIHostingController`'s
/// `sizeThatFits(in:)` reports the natural layout (SwiftUI draws `Text` without
/// backing `UILabel`s, so there is nothing to introspect by label). The
/// non-punitive / non-blocking / separate-from-outcome invariants are therefore
/// asserted where they actually live: the option data model and `CravingState`'s
/// real behaviour.
///
/// Guarded here:
/// - the option SET is exactly the three shame-free choices, distinct, correctly
///   mapped, never `.notApplicable` (symmetry of the offered set);
/// - recording a follow-through never touches the terminal outcome, never adds an
///   M5 interaction, and never blocks the close (P5 separation + non-blocking);
/// - the capture is wired into the close ONLY when the episode was prepared
///   (a taller natural layout when prepared, identical otherwise);
/// - the prompt and the prepared close introduce no horizontal overflow and the
///   prepared close still fits without scrolling, at 320/440 and XXL Dynamic Type.
@MainActor
final class PlanFollowThroughCaptureTests: XCTestCase {

    private func naturalFit(_ view: AnyView, width: CGFloat) -> CGSize {
        let host = UIHostingController(rootView: view)
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    private let optionTitles = ["I did", "Partly", "I didn't"]

    // MARK: Option set — shame-free, distinct, correctly mapped

    func testOptionSetIsThreeDistinctShameFreeChoices() {
        let options = PlanFollowThroughPrompt.options
        XCTAssertEqual(options.map(\.title), optionTitles, "the capture must offer exactly the three shame-free options")
        XCTAssertEqual(options.map(\.value), [.followed, .partial, .notFollowed],
                       "options must map to the three real follow-through values in order")
        XCTAssertEqual(Set(options.map(\.value)).count, 3, "the three follow-through values must be distinct")
        XCTAssertFalse(options.map(\.value).contains(.notApplicable),
                       ".notApplicable is the unprepared sentinel and must never be an offered choice")
    }

    // MARK: Behaviour — separate from outcome, non-blocking, no extra M5 interaction

    /// A genuine prepared episode driven to `.closed` through the public API, with
    /// an injected store the test can read back.
    private func preparedClosed(store: CravingStore) -> CravingState {
        let state = CravingState(store: store,
                                 notifications: NoopNotificationScheduler(),
                                 startedFromPreparation: true)
        state.startRecommended()   // -> .running (opens the episode Craving)
        state.finishRunningRound() // -> .outcome
        state.recordPassed()       // -> .closed, outcome .resisted
        return state
    }

    func testRecordingFollowThroughKeepsOutcomeAndDoesNotBlockClose() throws {
        let store = InMemoryCravingStore()
        let state = preparedClosed(store: store)

        XCTAssertTrue(state.shouldAskPlanFollowThrough, "a pre-arm episode must ask the follow-through")
        let before = try XCTUnwrap(store.all().first)
        XCTAssertEqual(before.outcome, .resisted)
        XCTAssertEqual(before.planFollowThrough, .notApplicable)
        let interactionsBefore = state.interactionCount

        // "I didn't" — the option most at risk of being read as failure.
        state.recordPlanFollowThrough(.notFollowed)

        let after = try XCTUnwrap(store.all().first)
        XCTAssertEqual(after.planFollowThrough, .notFollowed, "the follow-through must be recorded")
        XCTAssertEqual(after.outcome, .resisted,
                       "recording follow-through must NOT change the terminal outcome (P5: two independent truths)")
        XCTAssertEqual(state.interactionCount, interactionsBefore,
                       "the capture must not add an M5 interaction")
        XCTAssertEqual(state.phase, .closed, "the capture must not advance or re-enter the flow")

        // Non-blocking: "Done" still finishes the flow afterwards.
        XCTAssertFalse(state.isFinished)
        state.finish()
        XCTAssertTrue(state.isFinished, "\"Done\" must still dismiss after a follow-through is recorded")
    }

    func testAllThreeFollowThroughValuesRoundTripWithoutTouchingOutcome() throws {
        for value in [PlanFollowThrough.followed, .partial, .notFollowed] {
            let store = InMemoryCravingStore()
            let state = preparedClosed(store: store)
            state.recordPlanFollowThrough(value)
            let craving = try XCTUnwrap(store.all().first)
            XCTAssertEqual(craving.planFollowThrough, value)
            XCTAssertEqual(craving.outcome, .resisted, "\(value) must leave the outcome untouched")
        }
    }

    func testCaptureIsGatedOnPreparation() {
        let prepared = preparedClosed(store: InMemoryCravingStore())
        XCTAssertTrue(prepared.shouldAskPlanFollowThrough)

        let unprepared = CravingState.preview(.closed)
        XCTAssertFalse(unprepared.shouldAskPlanFollowThrough,
                       "an ordinary (non-pre-arm) close must never show the capture")
    }

    // MARK: Rendered — the prompt is actually inserted only when prepared

    /// The prepared close lays out taller than the otherwise-identical unprepared
    /// close (same close line, same buttons) — proof the prompt card is inserted
    /// on the prepared path and absent otherwise, without needing to read text.
    func testPreparedCloseRendersTheExtraCapture() {
        let width: CGFloat = 375
        let prepared = naturalFit(AnyView(ClosedView(state: preparedClosed(store: InMemoryCravingStore()))), width: width)
        let unprepared = naturalFit(AnyView(ClosedView(state: .preview(.closed))), width: width)
        XCTAssertGreaterThan(
            prepared.height, unprepared.height + 40,
            "the prepared close (\(prepared.height)pt) should be materially taller than the unprepared close "
            + "(\(unprepared.height)pt) — the follow-through card does not appear to be inserted"
        )
    }

    // MARK: No horizontal overflow / still fits without scrolling

    func testPromptFitsWidthWithoutOverflow() {
        for width in [CGFloat(320), 440] {
            let fit = naturalFit(AnyView(PlanFollowThroughPrompt { _ in }.frame(width: width)), width: width)
            XCTAssertLessThanOrEqual(fit.width, width + 1,
                                     "follow-through prompt ideal width \(fit.width)pt exceeds \(Int(width))pt")
        }
        let xxl = naturalFit(
            AnyView(PlanFollowThroughPrompt { _ in }.frame(width: 320).environment(\.dynamicTypeSize, .xxxLarge)),
            width: 320)
        XCTAssertLessThanOrEqual(xxl.width, 320 + 1, "follow-through prompt overflows 320pt at XXL Dynamic Type")
    }

    func testPreparedCloseFitsWithoutScrollingOnSE() {
        // SE (375×667): the whole prepared close, capture included, must not need
        // to scroll — the same no-scroll bar CravingOverflowRegressionTests holds
        // the unprepared close to.
        let se = CGSize(width: 375, height: 667)
        let normal = naturalFit(AnyView(ClosedView(state: preparedClosed(store: InMemoryCravingStore()))), width: se.width)
        XCTAssertLessThanOrEqual(normal.height, se.height,
                                 "prepared close is \(normal.height)pt tall — taller than SE (\(se.height)pt) without a ScrollView")
        XCTAssertLessThanOrEqual(normal.width, se.width + 1, "prepared close overflows SE width")

        let xxl = naturalFit(
            AnyView(ClosedView(state: preparedClosed(store: InMemoryCravingStore())).environment(\.dynamicTypeSize, .xxxLarge)),
            width: se.width)
        XCTAssertLessThanOrEqual(xxl.height, se.height,
                                 "prepared close at XXL is \(xxl.height)pt — taller than SE (\(se.height)pt)")
        XCTAssertLessThanOrEqual(xxl.width, se.width + 1, "prepared close overflows SE width at XXL")
    }
}
