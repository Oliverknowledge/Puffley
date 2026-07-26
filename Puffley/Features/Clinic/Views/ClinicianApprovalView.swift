import SwiftUI

/// The last gate. Nothing is a plan until this screen is tapped.
///
/// **It states what is being taken on, not what was done.** A summary of counts would
/// be a receipt; this is a decision, so the screen names the things a clinician is
/// accountable for — what Puffley will do between appointments, what it will refuse,
/// what they changed, what they left out, and when it stops.
///
/// The patient's confirmation is shown as a precondition rather than a tick in a list:
/// `clinicianApproves()` will not proceed without it, and saying so here means the
/// button never fails silently.
struct ClinicianApprovalView: View {
    let draft: ConsultationDraft
    let clinicianName: String
    let patientVerified: Bool
    var onApprove: () -> Void
    var onBack: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    verification
                    undertakings
                    if !draft.removedItems.isEmpty { omissions }
                    attribution
                    Spacer(minLength: Space.s7)
                }
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .pageEntrance(appeared)
            }
            .safeAreaInset(edge: .bottom) {
                BottomCTABar(primaryTitle: Copy.approve, isEnabled: patientVerified) {
                    PuffleyHaptic.commit.perform()
                    onApprove()
                } secondary: {
                    TertiaryButton(Copy.back) {
                        PuffleyHaptic.selection.perform()
                        onBack()
                    }
                }
            }
        }
        .onAppear { appeared = true }
    }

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

    @ViewBuilder private var verification: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: patientVerified ? "checkmark.circle.fill" : "circle")
                .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                .foregroundStyle(patientVerified ? Palette.primary : Palette.inkTertiary)
                .accessibilityHidden(true)
            Text(patientVerified
                 ? Copy.verified(draft.patientFirstName.trimmed)
                 : Copy.notVerified)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s5)
        .background(patientVerified ? Palette.primaryTint : Palette.surfaceSunken,
                    in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// What the clinician is delegating, in plain sentences.
    @ViewBuilder private var undertakings: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(Copy.undertakingsHeading)
                .font(Typo.title2)
                .foregroundStyle(Palette.inkPrimary)

            line("target", Copy.goalLine(draft.goal.text))
            if !includedInterventions.isEmpty {
                line("hand.raised.fingers.spread", Copy.offerLine(includedInterventions))
            }
            line("lock", Copy.refuseLine)
            line("calendar", draft.reviewDate.map { Copy.reviewLine($0.formatted(.dateTime.day().month(.wide))) }
                 ?? Copy.noReviewLine)
            if draft.editedItemCount > 0 {
                line("pencil", Copy.editedLine(draft.editedItemCount))
            }
        }
        .padding(Space.s5)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(Palette.hairline, lineWidth: 1))
    }

    @ViewBuilder private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: symbol)
                .font(.system(size: IconSize.leadingSymbol, weight: .medium))
                .foregroundStyle(Palette.primary)
                .frame(width: IconSize.leadingSymbol)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.body)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// What was deliberately left out.
    ///
    /// An omission is as much a clinical decision as an inclusion, and it is the one
    /// thing a clinician cannot see by reading the plan — so it is stated here, at the
    /// moment they take responsibility for it.
    @ViewBuilder private var omissions: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(Copy.omissionsHeading)
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
            ForEach(draft.removedItems) { item in
                Text("• \(item.extractedText)")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s4)
        .background(Palette.surfaceSunken, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var attribution: some View {
        Text(Copy.attribution(clinicianName.trimmed))
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var includedInterventions: [String] {
        draft.interventions.filter { $0.item.isIncluded }.map(\.item.text)
    }

    enum Copy {
        static let title = "Do you approve this plan?"
        static let subtitle = "Once you approve, this is what Puffley follows between now and the review. Nothing here changes without you."
        static let approve = "Yes, this is the plan I approve"
        static let back = "Go back and change something"

        static func verified(_ name: String) -> String {
            name.isEmpty
                ? "The patient has confirmed this is what they meant."
                : "\(name) has confirmed this is what they meant."
        }
        static let notVerified = "The patient hasn't confirmed this yet. Show it to them first."

        static let undertakingsHeading = "What you're delegating"

        static func goalLine(_ goal: String) -> String {
            "Puffley will support them towards: \(goal)."
        }

        static func offerLine(_ items: [String]) -> String {
            items.count == 1
                ? "It may offer: \(items[0].lowercasedFirst)."
                : "It may offer \(items.count) things you named, and nothing else."
        }

        static let refuseLine = "It will refuse medication questions and save them for you."

        static func reviewLine(_ day: String) -> String {
            "It stops following this plan after \(day)."
        }
        static let noReviewLine = "You set no review date, so Puffley retires this plan automatically after six months."

        static func editedLine(_ n: Int) -> String {
            n == 1 ? "One line is in your words rather than Puffley's."
                   : "\(n) lines are in your words rather than Puffley's."
        }

        static let omissionsHeading = "You left these out"

        static func attribution(_ name: String) -> String {
            name.isEmpty
                ? "The patient will see this plan as coming from their clinician."
                : "The patient will see this plan as coming from \(name)."
        }
    }
}


#if DEBUG
#Preview("Approval") {
    ClinicianApprovalView(draft: ClinicPreviewFixture.messyDraft(),
                          clinicianName: "Dr Amara Chen",
                          patientVerified: true,
                          onApprove: {}, onBack: {})
}
#endif
