import SwiftUI

/// The "Your patterns" screen (personal-patterns contract §8). One focused,
/// calm surface — NOT a chart dashboard. Top to bottom: the deterministic /
/// Claude **overview** paragraph, a small number of **finding cards** (in the
/// engine's order, capped), a **cold-start / learning** card, and a secondary
/// **plans-honoured** line. When there is nothing yet it shows a gentle
/// "still learning" state whose reassurance is the overview copy itself
/// ("keep leaning on whatever helps you in the moment").
///
/// This view computes NO numbers and invents NO finding/observation strings:
/// the overview comes from `state.overview`, every card sentence and the
/// plans-honoured line come from `PersonalPatternsCopy`. It only lays them out.
public struct PersonalPatternsView: View {
    @Bindable private var state: PersonalPatternsState

    /// The engine already ranks findings by coverage then recency; the screen
    /// shows only the strongest few so it never becomes a dashboard (§8).
    private let maxFindings = 4

    @State private var appeared = false

    public init(state: PersonalPatternsState) {
        self.state = state
    }

    private var report: PersonalPatternsReport { state.report }
    private var findings: [PersonalPatternFinding] { Array(report.findings.prefix(maxFindings)) }
    private var isEmpty: Bool {
        report.findings.isEmpty && report.learning.isEmpty && report.plansHonoured == nil
    }

    public var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    overviewSection
                    ForEach(findings) { finding in
                        PatternFindingCard(finding: finding)
                    }
                    if !report.learning.isEmpty {
                        PatternsLearningCard(learning: report.learning)
                    }
                    if let plans = report.plansHonoured {
                        plansHonouredLine(plans)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s8)
                .pageEntrance(appeared)
            }
        }
        .onAppear {
            appeared = true
            if state.overview.isEmpty { state.load() }
        }
    }

    // MARK: Header

    private var header: some View {
        Text("Your patterns")
            .font(Typo.title1)
            .foregroundStyle(Palette.inkPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Overview

    /// Dedup guard (contract §4.1): the overview must be a *synthesis* of the whole
    /// picture — never the finding cards' own sentences read back at the reader.
    /// The deterministic overview (`PersonalPatternsCopy.overview`) is literally the
    /// first findings' sentences joined, so with findings on screen the overview
    /// repeats them word-for-word (an exact-match check misses this because the
    /// overview is the *concatenation* of several findings, equal to none singly).
    /// So the overview is suppressed whenever it *contains* any shown finding's
    /// sentence — the card becomes the one place that sentence lives. A genuine
    /// Claude synthesis that doesn't quote a finding verbatim is kept. Copy is still
    /// owned entirely by `state`/`PersonalPatternsCopy`; this only chooses whether to
    /// show it.
    private var overviewDuplicatesAShownFinding: Bool {
        let overview = state.overview.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !overview.isEmpty else { return false }
        return findings.contains { finding in
            let sentence = PersonalPatternsCopy.findingSentence(finding)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return !sentence.isEmpty && overview.contains(sentence)
        }
    }

    @ViewBuilder
    private var overviewSection: some View {
        if state.isLoadingOverview && state.overview.isEmpty {
            HStack(spacing: Space.s3) {
                SwiftUI.ProgressView()
                    .tint(Palette.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Gathering your patterns")
        } else if !state.overview.isEmpty && !overviewDuplicatesAShownFinding {
            Text(state.overview)
                .font(isEmpty ? Typo.body : Typo.title2)
                .foregroundStyle(isEmpty ? Palette.inkSecondary : Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Plans honoured (secondary, §5)

    private func plansHonouredLine(_ summary: PlansHonouredSummary) -> some View {
        let line = PersonalPatternsCopy.plansHonouredLine(summary)
        return Text(line)
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(line)
    }
}

#if DEBUG
#Preview("Patterns — moderate + early, 320pt") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.moderateReport))
        .frame(width: 320)
}

#Preview("Patterns — moderate + early, 440pt") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.moderateReport))
        .frame(width: 440)
}

#Preview("Patterns — early only") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.earlyReport))
}

#Preview("Patterns — cold start") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.coldStartReport))
}

#Preview("Patterns — plans honoured") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.plansHonouredReport))
}

#Preview("Patterns — empty") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.emptyReport))
}

#Preview("Patterns — XXL Dynamic Type") {
    PersonalPatternsView(state: PersonalPatternsPreview.state(PersonalPatternsPreview.moderateReport))
        .frame(width: 320)
        .environment(\.dynamicTypeSize, .xxxLarge)
}
#endif
