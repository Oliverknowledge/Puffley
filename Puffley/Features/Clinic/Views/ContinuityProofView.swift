import SwiftUI

/// Proof that the approved plan changed what Puffley does.
///
/// **Nothing on this screen is written by hand.** Both answers are produced by asking
/// the app's real medication path the same question twice — once with no plan, once
/// with the plan just approved — through `MedicationBoundary.result`, the identical
/// function the craving flow calls. The screen renders whatever comes back. If the
/// plan stopped changing Puffley's behaviour tomorrow, this screen would stop showing
/// a difference, which is the only kind of demonstration worth putting in front of
/// someone.
///
/// The questions are asked against an **in-memory** question store, so running the
/// proof never writes into the patient's real saved questions.
struct ContinuityProofView: View {
    let plan: ContinuityPlan
    var onDone: () -> Void = {}

    @State private var appeared = false
    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The question a patient actually asks, and the one the clinician explicitly
    /// parked in the consultation.
    static let question = "Should I start on nicotine patches?"

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    asked
                    answer(Copy.beforeTitle, comparison.before, level: .claudeReading, isAfter: false)
                    if revealed {
                        answer(Copy.afterTitle, comparison.after, level: .userWords, isAfter: true)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                        explanation
                            .transition(.opacity)
                    }
                    Spacer(minLength: Space.s7)
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .pageEntrance(appeared)
            }
            .safeAreaInset(edge: .bottom) {
                if revealed {
                    BottomCTABar(primaryTitle: Copy.done) {
                        PuffleyHaptic.commit.perform()
                        onDone()
                    }
                } else {
                    BottomCTABar(primaryTitle: Copy.reveal) {
                        PuffleyHaptic.commit.perform()
                        withAnimation(reduceMotion ? nil : Motion.control) { revealed = true }
                    }
                }
            }
        }
        .onAppear { appeared = true }
    }

    // MARK: - The real call

    /// Both answers, from the app's own boundary.
    private var comparison: (before: String, after: String) {
        let store = InMemoryClinicalQuestionStore()
        // Same function, same question, same store — the ONLY difference is whether a
        // plan is present. That is what makes this a comparison rather than an
        // illustration.
        let before = MedicationBoundary.result(for: Self.question, store: store, plan: nil)
        let after = MedicationBoundary.result(for: Self.question, store: store, plan: plan)
        return (before.message, after.message)
    }

    /// Whether the plan actually named medication, which is what licenses the "after"
    /// answer to name the clinician. Read from the plan rather than assumed, so the
    /// footnote cannot claim more than the document says.
    private var clinicianNamedMedication: Bool { plan.prohibits(.medication) }

    // MARK: - Parts

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.title)
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(Copy.subtitle)
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var asked: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(Copy.askedLabel)
                .font(Typo.caption)
                .foregroundStyle(Palette.inkTertiary)
            HStack(alignment: .top, spacing: Space.s3) {
                ProvenanceGlyph(.userWords)
                Text(Self.question)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func answer(_ title: String, _ text: String,
                                     level: ProvenanceLevel, isAfter: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: isAfter ? "checkmark.seal.fill" : "circle.dashed")
                    .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                    .foregroundStyle(isAfter ? Palette.primary : Palette.inkTertiary)
                    .accessibilityHidden(true)
                Text(title)
                    .font(Typo.subhead)
                    .foregroundStyle(isAfter ? Palette.inkSecondary : Palette.inkTertiary)
            }
            Text(text)
                .font(Typo.body)
                .foregroundStyle(isAfter ? Palette.inkPrimary : Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(isAfter ? Palette.primaryTint : Palette.surface,
                    in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(isAfter ? Palette.primary.opacity(0.3) : Palette.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(text)")
    }

    /// What actually changed, and — just as importantly — what did not.
    ///
    /// The refusal itself is not new: Puffley refuses medication questions with or
    /// without a plan (`ContinuityAuthority.alwaysProhibited`). Claiming the plan
    /// created the boundary would be a better demo and a worse truth, so the screen
    /// says which half the clinician is responsible for.
    @ViewBuilder private var explanation: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.whatChangedTitle)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
            ForEach(points, id: \.self) { point in
                HStack(alignment: .top, spacing: Space.s3) {
                    Circle()
                        .fill(Palette.primary)
                        .frame(width: 5, height: 5)
                        .padding(.top, 7)
                        .accessibilityHidden(true)
                    Text(point)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Space.s5)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var points: [String] {
        var points: [String] = []
        if clinicianNamedMedication, let name = ContinuityAuthority.clinicianName(plan: plan) {
            points.append(Copy.pointNamed(name))
        }
        if plan.reviewDate != nil { points.append(Copy.pointReview) }
        if !plan.allowedInterventions.isEmpty { points.append(Copy.pointInterventions) }
        points.append(Copy.pointAlways)
        return points
    }

    enum Copy {
        static let title = "What changes for the patient"
        static let subtitle = "Puffley asked itself the same question twice — once as it was before this appointment, once with your plan in place. These are its actual answers."
        static let askedLabel = "THE PATIENT ASKS"
        static let beforeTitle = "Before your plan"
        static let afterTitle = "With your plan"
        static let reveal = "Show me the difference"
        static let done = "Done"

        static let whatChangedTitle = "What your plan changed"

        static func pointNamed(_ name: String) -> String {
            "The refusal now says \(name) asked for it, because you did — Puffley can only name you when the plan actually records it."
        }
        static let pointReview = "The question is held for the review date you set, rather than just saved."
        static let pointInterventions = "In a craving, Puffley now leads with the moves you named, and won't offer one you didn't."
        static let pointAlways = "The refusal itself isn't new — Puffley never advises on medication, plan or no plan. Your plan changed who it can credit, and what it does instead."
    }
}

#if DEBUG
#Preview("Proof") {
    ContinuityProofView(plan: try! ContinuityPlanRendering.render(ClinicPreviewFixture.draft()))
}
#endif
