import SwiftUI

/// "The rule vs. Puffley" — the moment that makes Claude's necessity undeniable.
/// The same signal, two verdicts: a simple rule says the identical generic thing
/// regardless of the day, while Puffley reads which of *your own* days this is
/// (and, sometimes, decides not to interrupt). Provenance-grounded — both lines
/// come from real logic, not a script.
struct AgentReasoningCompareView: View {
    let comparison: AgentReasoningComparison
    var onDone: (() -> Void)? = nil

    /// Shown while the live Claude read is still in flight.
    ///
    /// The rule's verdict needs no network — it is a place and a count — so holding the
    /// whole screen back until Claude answers meant 6–16 seconds of blank Today screen
    /// before anything appeared. Worse, it wasted the wait: the honest thing to show
    /// while Puffley is reading is *the rule that already decided*, which is exactly the
    /// comparison this screen exists to make. The pause becomes the argument.
    var isReading: Bool = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    ruleCard
                    if isReading { readingCard } else { claudeCard }
                    if !isReading { footer }
                    // The answer replaces the wait in place, so the eye stays where the
                    // reasoning appears rather than being thrown by a jump.
                    if let onDone, !isReading {
                        PrimaryButton("Got it") { PuffleyHaptic.commit.perform(); onDone() }
                            .padding(.top, Space.s2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
                .animation(.easeInOut(duration: 0.35), value: isReading)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Why not just a rule?")
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("You left \(comparison.placeLabel). Here's what a simple rule would do — and what Puffley did instead.")
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The blind rule — muted on purpose.
    private var ruleCard: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Image(systemName: "gearshape").foregroundStyle(Palette.inkTertiary).accessibilityHidden(true)
                Text("A simple rule").font(Typo.subhead).foregroundStyle(Palette.inkTertiary)
                Spacer(minLength: 0)
                Text("same every day").font(Typo.caption).foregroundStyle(Palette.inkTertiary)
            }
            Text("\u{201C}\(comparison.ruleLine)\u{201D}")
                .font(Typo.body).foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(comparison.ruleWouldAct
                 ? "It only checks the place and a count — so it would nudge you here, blind to what today is actually like."
                 : "It only checks the place and a count.")
                .font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.surfaceSunken))
    }

    /// The waiting state, in the shape the answer will take.
    ///
    /// It says what Puffley is doing and, crucially, *how many* of the person's own past
    /// moments it is weighing — a number the device already knows without asking anyone.
    /// So the wait itself carries the point: the rule above did not look at any of them.
    private var readingCard: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: "sparkles").foregroundStyle(Palette.primary).accessibilityHidden(true)
                Text("Puffley's read").font(Typo.subhead).foregroundStyle(Palette.primary)
                Spacer(minLength: 0)
                SwiftUI.ProgressView().controlSize(.small)
            }
            Text(Copy.reading)
                .font(Typo.title2).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(Copy.readingDetail(comparison.supportingCount + comparison.contradictingCount))
                .font(Typo.footnote).foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.primaryTint))
        .accessibilityElement(children: .combine)
    }

    enum Copy {
        static let reading = "Reading today against the moments you've had before\u{2026}"

        /// Names the count, never a conclusion — the answer has not arrived yet, and
        /// claiming one here would be inventing it.
        static func readingDetail(_ count: Int) -> String {
            guard count > 0 else { return "The rule above has already decided. Puffley is still looking." }
            return "\(count) past \(count == 1 ? "moment" : "moments") at this place. The rule above looked at none of them."
        }
    }

    /// Claude's adaptive read — the star.
    private var claudeCard: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: "sparkles").foregroundStyle(Palette.primary).accessibilityHidden(true)
                Text("Puffley's read").font(Typo.subhead).foregroundStyle(Palette.primary)
                Spacer(minLength: 0)
                if comparison.isSample {
                    Text("SAMPLE")
                        .font(Typo.caption).foregroundStyle(Palette.inkOnColor)
                        .padding(.horizontal, Space.s2).padding(.vertical, 2)
                        .background(Capsule().fill(Palette.inkTertiary))
                        .accessibilityLabel("Sample content, not a live reading")
                }
            }
            if comparison.isSample {
                Text("An illustration of how Puffley reads a day — not a live call. The live version reasons with Claude in real time.")
                    .font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(comparison.claudeRead)
                .font(Typo.title2).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let alt = comparison.claudeAlternative, !alt.isEmpty {
                Text(alt).font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Grounding: it read the person's OWN episodes, for and against.
            if comparison.claudeActed && (comparison.supportingCount + comparison.contradictingCount) > 0 {
                HStack(spacing: Space.s2) {
                    evidenceChip("\(comparison.supportingCount) that looked like today", filled: true)
                    if comparison.contradictingCount > 0 {
                        evidenceChip("\(comparison.contradictingCount) that didn't", filled: false)
                    }
                }
            }
            if !comparison.claudeActed && comparison.ruleWouldAct {
                Text("So Puffley held back — the rule would have interrupted you; Puffley read today and didn't.")
                    .font(Typo.subhead).foregroundStyle(Palette.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.primaryTint))
    }

    private func evidenceChip(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(Typo.caption)
            .foregroundStyle(filled ? Palette.inkOnColor : Palette.primary)
            .padding(.horizontal, Space.s3).padding(.vertical, Space.s1)
            .background(Capsule().fill(filled ? Palette.primary : Palette.surface))
    }

    private var footer: some View {
        Text("The rule fires the same way every day. Puffley reads which of your days this is — that's the part a rule can't do.")
            .font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
#Preview("Rule vs Puffley — acted") {
    AgentReasoningCompareView(comparison: AgentReasoningComparison(
        placeLabel: "work",
        ruleLine: "You've just left work, and this has been a difficult window before.",
        ruleWouldAct: true,
        claudeRead: "Today's stress echoes the tougher weekday afternoons that sometimes led to a slip, though it's landing earlier than usual.",
        claudeAlternative: "It could also be an ordinary end to the day.",
        supportingCount: 2, contradictingCount: 3, claudeActed: true), onDone: {})
}

#Preview("Rule vs Puffley — held back") {
    AgentReasoningCompareView(comparison: AgentReasoningComparison(
        placeLabel: "work",
        ruleLine: "You've just left work, and this has been a difficult window before.",
        ruleWouldAct: true,
        claudeRead: "Today looks more like your easy social evenings, which you've generally gotten through fine.",
        claudeAlternative: nil,
        supportingCount: 0, contradictingCount: 0, claudeActed: false), onDone: {})
}
#endif
