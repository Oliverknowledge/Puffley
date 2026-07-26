import SwiftUI

/// The imported plan, shown to the patient exactly as it was received.
///
/// **Everything on this screen is quoted, not paraphrased.** Each item carries the
/// clinician's own words underneath it, because a plan the person cannot check
/// against what they remember being said is a plan they have to take on trust.
///
/// **Untrusted text.** Every string here arrived inside a QR code. Puffley-voiced
/// copy (`patientSummary`) is run through `ProhibitedLanguage` and dropped if it
/// trips; quoted clinician words are shown as quotes, but a quote that trips the
/// denylist is withheld rather than rendered — an injected "increase your dose to
/// 40mg" must not reach the screen just because it arrived wearing quotation marks.
struct ContinuityPlanSummaryView: View {
    let plan: ContinuityPlan
    var now: Date = Date()

    private var clinician: String { ContinuityAuthority.clinicianName(plan: plan) ?? "Your clinician" }
    private var isActive: Bool { plan.isActive(now: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            header

            if let summary = plan.patientSummary?.trimmedNonEmpty, safeToShow(summary) {
                Text(summary)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            section("What you agreed to aim for", items: [plan.goal])
            if !plan.triggers.isEmpty {
                section("The moments \(clinician) named", items: plan.triggers)
            }
            if !plan.allowedInterventions.isEmpty {
                section("What \(clinician) asked Puffley to offer",
                        items: plan.allowedInterventions.map {
                            ContinuityPlan.SourcedText(text: $0.text, source: $0.source)
                        })
            }

            prohibitions
            escalations
            uncertainty
        }
    }

    // MARK: - Header

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("From \(clinician)")
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)
            Text(statusLine)
                .font(Typo.footnote)
                .foregroundStyle(isActive ? Palette.inkTertiary : Palette.inkSecondary)
        }
    }

    /// Says plainly when the plan stops counting. A lapsed plan is not hidden — the
    /// person should be able to see that Puffley has gone back to standing alone.
    private var statusLine: String {
        guard isActive else {
            return "This plan has lapsed. Puffley is no longer using it — ask \(clinician) for a current one."
        }
        guard let review = plan.reviewDate else {
            return "No review date was set, so Puffley will stop using this on \(day(plan.expiry()))."
        }
        return "Until your review on \(day(review))."
    }

    // MARK: - Sections

    @ViewBuilder private func section(_ title: String, items: [ContinuityPlan.SourcedText]) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            sectionTitle(title)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(safeToShow(item.text) ? item.text : withheld)
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkPrimary)
                    quote(item.source)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.s4)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    /// The two kinds of prohibition, side by side and labelled differently. This is
    /// the honest version of the feature: `medication` carries "Always", because it
    /// holds with or without a clinician, and no plan can take it off this list.
    @ViewBuilder private var prohibitions: some View {
        let effective = ContinuityAuthority.effectiveProhibitedTopics(plan: plan)
            .sorted { $0.rawValue < $1.rawValue }
        VStack(alignment: .leading, spacing: Space.s3) {
            sectionTitle("What Puffley won't advise on")
            ForEach(effective, id: \.self) { topic in
                HStack(alignment: .top, spacing: Space.s3) {
                    Text(label(for: topic))
                        .font(Typo.body)
                        .foregroundStyle(Palette.inkPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(ContinuityAuthority.alwaysProhibited.contains(topic) ? "Always" : "Asked for")
                        .font(Typo.caption)
                        .foregroundStyle(Palette.inkTertiary)
                }
                .padding(Space.s4)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    @ViewBuilder private var escalations: some View {
        if !plan.escalationRules.isEmpty {
            VStack(alignment: .leading, spacing: Space.s3) {
                sectionTitle("When to go back to \(clinician)")
                ForEach(Array(plan.escalationRules.enumerated()), id: \.offset) { _, rule in
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text(safeToShow(rule.condition) ? rule.condition : withheld)
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkPrimary)
                        Text(action(rule.action))
                            .font(Typo.subhead)
                            .foregroundStyle(Palette.inkSecondary)
                        quote(rule.source)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.s4)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    /// Uncertainty is reported, never resolved by guessing — so it is on the screen
    /// rather than in a log.
    @ViewBuilder private var uncertainty: some View {
        if !plan.confidence.uncertain.isEmpty {
            VStack(alignment: .leading, spacing: Space.s2) {
                sectionTitle("Worth checking with \(clinician)")
                ForEach(plan.confidence.uncertain, id: \.self) { note in
                    Text("• \(safeToShow(note) ? note : withheld)")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Parts

    @ViewBuilder private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Typo.subhead)
            .foregroundStyle(Palette.inkSecondary)
    }

    /// The clinician's verbatim words. Styled as a quotation and attributed, so it
    /// never reads as Puffley speaking.
    @ViewBuilder private func quote(_ source: String) -> some View {
        Text(safeToShow(source) ? "“\(source)”" : withheld)
            .font(Typo.footnote)
            .italic()
            .foregroundStyle(Palette.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var withheld: String {
        "Puffley isn't showing these words — ask \(clinician) about this one."
    }

    private func safeToShow(_ text: String) -> Bool {
        ProhibitedLanguage.firstMatch(in: text) == nil
    }

    private func label(for topic: ContinuityPlan.ProhibitedTopic) -> String {
        switch topic {
        case .medication:    return "Medicines, patches and strengths"
        case .dosage:        return "How much of something to take"
        case .diagnosis:     return "Whether you have a condition"
        case .referral:      return "Referrals and waiting lists"
        case .otherClinical: return "Other clinical questions"
        }
    }

    private func action(_ action: ContinuityPlan.EscalationRule.Action) -> String {
        switch action {
        case .bookAppointment:  return "Book an appointment."
        case .contactClinician: return "Get in touch with \(clinician)."
        case .seekSupport:      return "Reach out for support."
        }
    }

    private func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide))
    }
}

// `trimmedNonEmpty` now lives on `String` in ClinicStrings.swift, shared with the
// clinician-side feature that authors these plans. Same behaviour, one definition.

#if DEBUG
#Preview("Continuity plan — active") {
    ScrollView {
        ContinuityPlanSummaryView(plan: try! ContinuityPlanDecoder.decode(ContinuityPlanFixture.json()))
            .padding(Space.s5)
    }
    .background(Palette.canvas)
}
#endif
