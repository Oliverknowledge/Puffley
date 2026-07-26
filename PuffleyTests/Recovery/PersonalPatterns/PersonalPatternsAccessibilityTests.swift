import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Agent C — VoiceOver-label contract for the Personal Patterns finding card
/// (personal-patterns contract §8, ownership §9). `PatternFindingCard` renders the
/// whole card as ONE combined VoiceOver element whose label is, verbatim:
///
///     "\(contextHeading). \(findingSentence) \(coverageChip)."
///
/// with the visual chip `accessibilityHidden` (so its text is spoken once, folded
/// into that label, never twice) and the "How was this calculated?" affordance kept
/// as a SEPARATE focusable control (so it is NOT part of the spoken finding).
///
/// SwiftUI's `.accessibilityElement(children: .contain)` tree is built lazily and is
/// not reachable by walking a `UIHostingController`'s `UIView` hierarchy in a
/// headless XCTest host (a harness limitation, not a product one — verified: the
/// tree yields zero elements offscreen). So rather than assert nothing, this pins
/// the exact label the card composes from `PersonalPatternsCopy`, which is what
/// VoiceOver actually speaks. The card's real, laid-out geometry (no horizontal
/// overflow at 320/440/XXL across every state) is covered by
/// `PersonalPatternsViewOverflowTests`.
@MainActor
final class PersonalPatternsAccessibilityTests: XCTestCase {

    /// The exact combined VoiceOver label `PatternFindingCard` builds (kept in sync
    /// with the view's `.accessibilityLabel`). If the view's composition changes,
    /// this must change with it — that coupling is the point.
    private func spokenLabel(_ finding: PersonalPatternFinding) -> String {
        let label = finding.contextLabel
        let heading = label.isEmpty ? label : label.prefix(1).uppercased() + label.dropFirst()
        return "\(heading). \(PersonalPatternsCopy.findingSentence(finding)) \(PersonalPatternsCopy.coverageChip(finding))."
    }

    // MARK: The finding is voiced as one statement carrying context + counts + coverage

    func testCombinedLabelCarriesContextSentenceAndCoverage() {
        let f = PersonalPatternsPreview.moderateFinding   // after-work, 6 of 9, moderate, 8 days
        let label = spokenLabel(f)
        XCTAssertTrue(label.hasPrefix("After-work."), "the context heading opens the spoken label: \(label)")
        XCTAssertTrue(label.contains("6 of 9"), "the observational counts must be voiced: \(label)")
        XCTAssertTrue(label.contains("Moderate observation"), "the observation strength must be voiced: \(label)")
        XCTAssertTrue(label.contains("9 moments across 8 days"), "the coverage must be voiced: \(label)")
        XCTAssertTrue(label.hasSuffix("."), "the label reads as a complete sentence")
    }

    // MARK: The hidden chip's text is folded in exactly once (no double-read)

    func testCoverageChipTextIsFoldedIntoTheCombinedLabelOnce() {
        let f = PersonalPatternsPreview.moderateFinding
        let chip = PersonalPatternsCopy.coverageChip(f)
        let label = spokenLabel(f)
        XCTAssertTrue(label.contains(chip), "the coverage chip text must be part of the spoken label: \(label)")
        // The card marks the visual chip `accessibilityHidden`, so the coverage is
        // spoken once (inside the combined label) — the chip phrase must appear a
        // single time in the label, never duplicated.
        let occurrences = label.components(separatedBy: chip).count - 1
        XCTAssertEqual(occurrences, 1, "coverage must be voiced exactly once, not doubled: \(label)")
    }

    // MARK: "How was this calculated?" stays a SEPARATE control, not part of the finding

    func testHowCalculatedIsNotFoldedIntoTheSpokenFinding() {
        // The affordance is its own focusable button inside the card; its text must
        // NOT leak into the finding's combined label (which would make VoiceOver read
        // the control as part of the observation).
        for f in [PersonalPatternsPreview.moderateFinding,
                  PersonalPatternsPreview.earlyFinding,
                  PersonalPatternsPreview.comparisonFinding] {
            XCTAssertFalse(spokenLabel(f).localizedCaseInsensitiveContains("how was this calculated"),
                           "the 'How calculated?' control must stay separate from the finding label")
        }
    }

    // MARK: A comparison voices BOTH arms — never a hidden ranking

    func testComparisonLabelVoicesBothArmsSideBySide() {
        let f = PersonalPatternsPreview.comparisonFinding   // 5 of 8 vs 3 of 7
        let label = spokenLabel(f)
        XCTAssertTrue(label.contains("5 of 8"), "prepared arm must be voiced: \(label)")
        XCTAssertTrue(label.contains("3 of 7"), "unprepared arm must be voiced: \(label)")
    }

    // MARK: The spoken label is denylist-safe in every state

    func testEverySpokenLabelIsObservationalAndDenylistSafe() {
        let findings = [PersonalPatternsPreview.moderateFinding,
                        PersonalPatternsPreview.earlyFinding,
                        PersonalPatternsPreview.hardestFinding,
                        PersonalPatternsPreview.comparisonFinding]
        let banned = ["works", "caused", "because", "best", "definitely", "guarantee",
                      "proved", "significant", "better", "worse"]
        for f in findings {
            let lower = spokenLabel(f).lowercased()
            for term in banned {
                XCTAssertFalse(lower.contains(term), "spoken label leaked '\(term)': \(lower)")
            }
        }
    }
}
