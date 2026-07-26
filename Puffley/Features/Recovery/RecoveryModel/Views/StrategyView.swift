import SwiftUI

/// The Recovery Strategy made visible — Puffley showing that it is continually
/// working out how to support THIS person, not just narrating. It surfaces, in
/// plain observational language: what it's coming to understand, what changed in
/// its plan (or that nothing did), and what it's still unsure about. It NEVER shows
/// a confidence number — only "more sure / less sure" in words, always grounded and
/// non-causal. The deterministic engine already disposed of Claude's proposal; this
/// only renders the result.
struct StrategyView: View {
    let result: StrategyReviewResult
    var onDone: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    if let understanding = result.understanding {
                        section("What I'm coming to understand", understanding, tint: Palette.inkPrimary, star: true)
                    }
                    section("What I noticed", result.provenance, tint: Palette.inkSecondary)
                    changedCard
                    section("What I'm still not sure about", result.uncertainty, tint: Palette.inkSecondary)
                    if let onDone {
                        PrimaryButton("Got it") { PuffleyHaptic.commit.perform(); onDone() }
                            .padding(.top, Space.s2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Space.s3) {
            PuffleyMascot(.attentive, size: 52)
            Text("How I'm learning to support you")
                .font(Typo.display).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(_ title: String, _ body: String, tint: Color, star: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                if star { Image(systemName: "sparkles").foregroundStyle(Palette.primary).accessibilityHidden(true) }
                Text(title).font(Typo.subhead).foregroundStyle(star ? Palette.primary : Palette.inkTertiary)
            }
            Text(body).font(star ? Typo.title2 : Typo.body).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(star ? Space.s5 : 0)
        .background(star ? AnyShapeStyle(Palette.primaryTint) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// The forward move — what Puffley changed, or an honest no-change.
    private var changedCard: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Image(systemName: result.changed ? "arrow.triangle.2.circlepath" : "pause.circle")
                    .foregroundStyle(result.changed ? Palette.primary : Palette.inkTertiary)
                    .accessibilityHidden(true)
                Text(result.changed ? "What I'm changing" : "What I'm watching")
                    .font(Typo.subhead).foregroundStyle(result.changed ? Palette.primary : Palette.inkTertiary)
                Spacer(minLength: 0)
                Text(result.changed ? "Plan updated" : "No change yet")
                    .font(Typo.caption)
                    .foregroundStyle(result.changed ? Palette.primary : Palette.inkTertiary)
                    .padding(.horizontal, Space.s3).padding(.vertical, Space.s1)
                    .background(Capsule().fill(result.changed ? Palette.primaryTint : Palette.surfaceSunken))
            }
            Text(Self.describe(result.applied))
                .font(Typo.body).foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(result.changed ? Palette.primaryTint : Palette.surfaceSunken))
    }

    /// A plain, observational description of the applied transition.
    static func describe(_ transition: RecoveryTransition) -> String {
        switch transition {
        case .triggerShiftDetected(let c):
            return "I'll keep a closer eye on your \(c.placeLabel) window, around \(hour(c.startHour))–\(hour(c.endHour))."
        case .hypothesisCreated(let h):
            return "I'm starting to think: \(h.statement)"
        case .hypothesisStrengthened:
            return "A pattern I'd been watching has more support now — I'm a bit more sure of it."
        case .learningQuestionCreated(let q):
            return "I'd like to understand one thing better: \(q.question)"
        case .noChangeInsufficientEvidence(let reason):
            return "Nothing changed today — \(reason). I'll keep watching."
        default:
            return "I recorded what happened and kept watching."
        }
    }

    private static func hour(_ h: Int) -> String {
        let hr = ((h % 12) == 0) ? 12 : h % 12
        return "\(hr)\(h < 12 ? "am" : "pm")"
    }
}

#if DEBUG
#Preview("Strategy — changed") {
    StrategyView(result: StrategyReviewResult(
        applied: .triggerShiftDetected(HighRiskContext(placeLabel: "work", startHour: 15, endHour: 18,
                                                       confidence: .medium, supportingEvidenceIDs: [])),
        changed: true,
        provenance: "Late-afternoon episodes at work tagged with stress were followed by vaping in most recent cases.",
        uncertainty: "It's not yet clear whether Friday evenings behave the same way.",
        understanding: "Leaving work in the late afternoon tends to be your harder window."), onDone: {})
}
#Preview("Strategy — no change") {
    StrategyView(result: StrategyReviewResult(
        applied: .noChangeInsufficientEvidence(reason: "there isn't enough new evidence yet"),
        changed: false,
        provenance: "The last few days looked much like what I'd already seen.",
        uncertainty: "I'm still not sure whether sleep plays a part.",
        understanding: nil), onDone: {})
}
#endif
