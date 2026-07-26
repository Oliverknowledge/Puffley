import XCTest
import SwiftUI
@testable import Puffley

/// The redesigned Learn page: a days-on-plan hero, the chart, and one filled card for
/// the thing the person actually did.
///
/// The rule this suite exists to hold is the one the mockup broke: **no streak**.
/// `docs/ui-spec.md` rejects the streak card by name, and "current run: 0 days" is the
/// app telling someone who had one hard evening that they are back to nothing.
@MainActor
final class LearnLayoutTests: XCTestCase {

    // MARK: - Days on plan

    /// "On plan" counts logged days that came in under target. Days with nothing
    /// logged are excluded from BOTH halves — a day Puffley knows nothing about is not
    /// a day the person failed.
    func testTheFractionCountsOnlyLoggedDays() {
        let days = [day(under: true), day(under: false), gap(), day(under: true)]
        let report = report(days: days)
        let onPlan = report.days.filter(\.hasAnyEntries).filter(\.isUnderTarget).count
        let logged = report.days.filter(\.hasAnyEntries).count

        XCTAssertEqual(onPlan, 2)
        XCTAssertEqual(logged, 3, "the unlogged day is in neither half of the fraction")
        XCTAssertEqual(OnPlanHeroCard.Copy.onPlanValue(onPlan, of: logged), "2 of 3 days")
    }

    /// The caption names what the rest were, without a word for it — no "missed",
    /// no "failed", nothing the person has to defend.
    func testTheCaptionIsFactualNotPunitive() {
        XCTAssertEqual(OnPlanHeroCard.Copy.onPlanCaption(11, of: 14), "3 days were over.")
        XCTAssertEqual(OnPlanHeroCard.Copy.onPlanCaption(13, of: 14), "1 day was over.")
        XCTAssertEqual(OnPlanHeroCard.Copy.onPlanCaption(14, of: 14), "Every day you logged.")

        for caption in [OnPlanHeroCard.Copy.onPlanCaption(11, of: 14),
                        OnPlanHeroCard.Copy.onPlanCaption(0, of: 5)] {
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: caption))
            for banned in ["missed", "failed", "slipped", "bad day", "streak"] {
                XCTAssertFalse(caption.lowercased().contains(banned), "\(caption) contains \(banned)")
            }
        }
    }

    // MARK: - No streak, anywhere

    /// The guarantee. Every string this screen can produce is checked for the
    /// vocabulary `ui-spec.md` §251 forbids.
    func testNothingOnTheHeroSpeaksOfStreaks() {
        var strings = [OnPlanHeroCard.Copy.onPlanLabel,
                       OnPlanHeroCard.Copy.onPlanEmpty,
                       OnPlanHeroCard.Copy.thisWeekLabel]
        strings += [WeeklyChange.notEnoughHistory, .noPriorData,
                    .change(percent: 12, isEstimate: false),
                    .change(percent: -8, isEstimate: true),
                    .change(percent: 0, isEstimate: false)]
            .flatMap { [OnPlanHeroCard.Copy.weeklyValue($0), OnPlanHeroCard.Copy.weeklyDetail($0) ?? ""] }

        for text in strings where !text.isEmpty {
            for banned in ["streak", "run of", "best run", "current run", "in a row"] {
                XCTAssertFalse(text.lowercased().contains(banned),
                               "\"\(text)\" reintroduces the streak vocabulary ui-spec rejects")
            }
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: text))
        }
    }

    // MARK: - This week

    func testTheWeeklyColumnStatesDirectionPlainly() {
        XCTAssertEqual(OnPlanHeroCard.Copy.weeklyValue(.change(percent: 12, isEstimate: false)), "12% fewer")
        XCTAssertEqual(OnPlanHeroCard.Copy.weeklyValue(.change(percent: -8, isEstimate: false)), "8% more")
        XCTAssertEqual(OnPlanHeroCard.Copy.weeklyValue(.change(percent: 0, isEstimate: false)), "About the same")
        XCTAssertEqual(OnPlanHeroCard.Copy.weeklyValue(.notEnoughHistory), "First week")
        XCTAssertEqual(OnPlanHeroCard.Copy.weeklyDetail(.change(percent: 5, isEstimate: true)),
                       "Than last week — includes estimates.",
                       "an estimate is always declared as one")
    }

    // MARK: - The clinician's target

    func testTheTargetNamesTheClinicianAndHandlesZero() {
        XCTAssertEqual(OnPlanHeroCard.Copy.targetLabel(clinician: "Dr Chen"), "Dr Chen's target")
        XCTAssertEqual(OnPlanHeroCard.Copy.targetValue(5), "5 a day")
        XCTAssertEqual(OnPlanHeroCard.Copy.targetValue(0), "None a day",
                       "quitting entirely is a real target, not '0 a day'")
    }

    // MARK: - What's working

    /// The one filled card reports an action, not a measurement — and never claims a
    /// counterfactual ("saved", "avoided") nobody can know.
    func testTheWorkingCardReportsWhatTheyDid() {
        XCTAssertEqual(WhatsWorkingCard.Copy.headline(6), "6 cravings passed after a delay")
        XCTAssertEqual(WhatsWorkingCard.Copy.headline(1), "1 craving passed after a delay")
        XCTAssertEqual(WhatsWorkingCard.Copy.detail(minutes: 20),
                       "You created 20 minutes of space this week.")

        for text in [WhatsWorkingCard.Copy.headline(6), WhatsWorkingCard.Copy.detail(minutes: 20)] {
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: text))
            XCTAssertFalse(text.contains("!"), "no celebration punctuation")
            for banned in ["saved", "avoided", "prevented"] {
                XCTAssertFalse(text.lowercased().contains(banned), "\(text) claims a counterfactual")
            }
        }
    }

    // MARK: - It renders

    func testTheScreenRendersInEveryState() {
        for scenario in [ProgressScenario.empty, .sparse, .normal, .improving, .worsening] {
            let view = ProgressView(state: .preview(scenario)).frame(width: 390)
            XCTAssertNotNil(ImageRenderer(content: view).uiImage, "\(scenario) failed to render")
        }
    }

    func testTheHeroRendersWithAndWithoutAClinician() {
        let report = ProgressState.preview(.improving).report
        XCTAssertNotNil(ImageRenderer(content:
            OnPlanHeroCard(report: report, clinicianTarget: 5, clinician: "Dr Chen")
                .frame(width: 390)).uiImage)
        XCTAssertNotNil(ImageRenderer(content:
            OnPlanHeroCard(report: report).frame(width: 390)).uiImage)
    }

    // MARK: - Helpers

    private var counter = 0

    private func day(under: Bool) -> ProgressDay {
        counter += 1
        let start = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: counter, to: Date())!)
        return ProgressDay(id: start, date: start, hasAnyEntries: true,
                           actual: under ? 4 : 12, target: 10, containsEstimates: false)
    }

    private func gap() -> ProgressDay {
        counter += 1
        let start = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: counter, to: Date())!)
        return ProgressDay(id: start, date: start, hasAnyEntries: false,
                           actual: 0, target: 10, containsEstimates: false)
    }

    private func report(days: [ProgressDay]) -> ProgressReport {
        ProgressReport(days: days, weeklyChange: .change(percent: 12, isEstimate: false),
                       baseline: .init(baseline: 60, recentAverage: 47, percentBelow: 22, isEstimate: false),
                       trend: .improving, hasEnoughForChart: true, containsEstimates: false,
                       accessibilitySummary: "Fewer than last week.")
    }
}
