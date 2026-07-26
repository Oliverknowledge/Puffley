import SwiftUI

/// "This is what Puffley understood" — the plan, shown to the patient.
///
/// **The screen is turned around and handed over, so it is written for them.** No
/// clinical vocabulary, no editing, no evidence chips, no schema words. The clinician's
/// review screen is dense because a clinician is checking; this is spare because a
/// patient is recognising.
///
/// They are asked one question, and both answers are real: "yes, that's what I meant"
/// moves forward, and "not quite" goes straight back to the draft with the clinician's
/// verification cleared. A confirmation with only one available answer would be a
/// formality, and a formality is not consent.
struct PatientVerificationView: View {
    let draft: ConsultationDraft
    var onConfirm: () -> Void
    var onConcern: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    if let summary = draft.patientSummary?.trimmed, !summary.isEmpty {
                        Text(summary)
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    plan
                    Spacer(minLength: Space.s7)
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .pageEntrance(appeared)
            }
            .safeAreaInset(edge: .bottom) {
                BottomCTABar(primaryTitle: Copy.confirm) {
                    PuffleyHaptic.commit.perform()
                    onConfirm()
                } secondary: {
                    TertiaryButton(Copy.concern) {
                        PuffleyHaptic.selection.perform()
                        onConcern()
                    }
                }
            }
        }
        .onAppear { appeared = true }
    }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(draft.patientFirstName.trimmed.isEmpty
                 ? Copy.title
                 : Copy.titleNamed(draft.patientFirstName.trimmed))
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

    @ViewBuilder private var plan: some View {
        VStack(alignment: .leading, spacing: Space.s5) {
            block(Copy.goalHeading, items: [draft.goal].filter(\.isIncluded).map(\.text))
            block(Copy.triggersHeading, items: draft.triggers.filter(\.isIncluded).map(\.text))
            block(Copy.interventionsHeading, items: draft.interventions.filter { $0.item.isIncluded }.map(\.item.text))
            block(Copy.escalationsHeading, items: draft.escalations.filter { $0.item.isIncluded }.map(\.item.text))
            boundaries
            if let review = draft.reviewDate { reviewLine(review) }
        }
    }

    @ViewBuilder private func block(_ heading: String, items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text(heading)
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)
                ForEach(items, id: \.self) { text in
                    HStack(alignment: .top, spacing: Space.s3) {
                        Circle()
                            .fill(Palette.primary)
                            .frame(width: 6, height: 6)
                            .padding(.top, 8)
                            .accessibilityHidden(true)
                        Text(text)
                            .font(Typo.title2)
                            .foregroundStyle(Palette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Space.s5)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1))
            .accessibilityElement(children: .contain)
        }
    }

    /// The boundaries, in the second person and without the word "prohibition".
    /// Medication is always listed — it holds with or without a plan, and a patient
    /// should learn that here rather than the first time they ask.
    @ViewBuilder private var boundaries: some View {
        let extra = draft.prohibitions
            .filter { $0.item.isIncluded && !$0.isAlwaysEnforced }
            .map(\.item.text)
        VStack(alignment: .leading, spacing: Space.s3) {
            Text(Copy.boundariesHeading)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
            Text(Copy.medicationLine)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(extra, id: \.self) { text in
                Text(text)
                    .font(Typo.body)
                    .foregroundStyle(Palette.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func reviewLine(_ date: Date) -> some View {
        HStack(spacing: Space.s3) {
            Image(systemName: "calendar")
                .font(.system(size: IconSize.leadingSymbol))
                .foregroundStyle(Palette.inkSecondary)
                .accessibilityHidden(true)
            Text(Copy.reviewLine(date.formatted(.dateTime.day().month(.wide))))
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    enum Copy {
        static let title = "This is what Puffley understood"
        static let subtitle = "Have a read. If any of it isn't what you meant, say so now — nothing is set until you both agree."
        static let confirm = "Yes, that's what I meant"
        static let concern = "Not quite — let's change something"

        static func titleNamed(_ name: String) -> String {
            "\(name), this is what Puffley understood"
        }

        static let goalHeading = "What you're aiming for"
        static let triggersHeading = "When it's hardest"
        static let interventionsHeading = "What Puffley will offer"
        static let escalationsHeading = "When to come back"
        static let boundariesHeading = "What Puffley won't do"
        static let medicationLine = "It won't advise you on medicines, patches or strengths. If you ask, it saves the question for your clinician instead."

        static func reviewLine(_ day: String) -> String {
            "Puffley follows this plan until your review on \(day)."
        }
    }
}


#if DEBUG
#Preview("Patient verification") {
    PatientVerificationView(draft: ClinicPreviewFixture.draft(), onConfirm: {}, onConcern: {})
}
#endif
