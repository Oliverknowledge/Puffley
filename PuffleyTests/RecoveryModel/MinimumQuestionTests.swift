import XCTest
@testable import Puffley

/// The Minimum Question Policy must JUSTIFY every question: it may ask only when the
/// answer could change the read (an established but MIXED pattern, not already
/// answered). Everything else → silence.
final class MinimumQuestionTests: XCTestCase {

    private func ep(_ outcome: String, daysAgo: Int) -> EpisodeSummary {
        EpisodeSummary(sensedSignal: "leftSavedWorkRegion", placeLabel: "work", localHour: 17,
                       source: "claude", interpretation: "", proposedActionID: "startPreparedPause",
                       accepted: true, outcome: outcome, learningApplied: "",
                       occurredAt: Date().addingTimeInterval(Double(-daysAgo) * 86_400), descriptor: "stress")
    }

    func testAsksWhenEstablishedAndMixed() {
        let eps = [ep("vaped", daysAgo: 1), ep("passed", daysAgo: 2), ep("vaped", daysAgo: 3)]
        let q = MinimumQuestionPolicy.question(contextLabel: "hard work departures",
                                               episodes: eps, alreadyAnsweredToday: false)
        XCTAssertNotNil(q, "established + mixed outcomes → the answer could change the read")
        XCTAssertEqual(q?.contextLabel, "hard work departures")
    }

    func testSilentWhenSettled() {
        // All the same outcome → nothing new to learn from a delta.
        let eps = [ep("passed", daysAgo: 1), ep("passed", daysAgo: 2), ep("passed", daysAgo: 3)]
        XCTAssertNil(MinimumQuestionPolicy.question(contextLabel: "work",
                                                    episodes: eps, alreadyAnsweredToday: false))
    }

    func testSilentWhenNotEstablished() {
        let eps = [ep("vaped", daysAgo: 1), ep("passed", daysAgo: 2)] // only 2
        XCTAssertNil(MinimumQuestionPolicy.question(contextLabel: "work",
                                                    episodes: eps, alreadyAnsweredToday: false))
    }

    func testSilentWhenAlreadyAnswered() {
        let eps = [ep("vaped", daysAgo: 1), ep("passed", daysAgo: 2), ep("vaped", daysAgo: 3)]
        XCTAssertNil(MinimumQuestionPolicy.question(contextLabel: "work",
                                                    episodes: eps, alreadyAnsweredToday: true))
    }

    /// The one tap must actually change Claude's read: the factor overrides today's
    /// descriptor in the agent context.
    func testFactorOverridesTodayDescriptor() {
        var state = PersonalRecoveryState.empty
        state.recentEpisodes = [ep("vaped", daysAgo: 1)]  // would give todayDescriptor "stress"
        let (ctx, _) = AgentContextBuilder.build(
            signal: .leftSavedWorkRegion, placeLabel: "work", preparation: .prepared,
            preparedMinutes: 5, state: state, todayFactorOverride: DifferenceFactor.hardMeeting.rawValue)
        XCTAssertEqual(ctx.todayDescriptor, "hardMeeting")
    }
}
