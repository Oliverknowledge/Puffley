import SwiftUI

/// The Today screen's hero: how much of today's limit is left. **No ring,
/// gauge, or arc** — a number and what it means, nothing competing
/// (`docs/ui-spec.md` §8.4).
///
/// The hero counts **down**, not up. It previously read "0 of 50 today", which
/// borrows the progress-toward-a-goal shape every other app uses for steps and
/// workouts — so a limit read as a target to reach. Leading with what remains
/// states the same fact in the only framing that can't invert.
///
/// It also names its unit. `TodaySnapshot` counts puffs, and no screen said so.
///
/// Estimated totals (`snapshot.containsEstimates`) carry a leading `~`, per §1
/// "Data-honesty treatment". Over-limit shifts the numeral colour to
/// `Palette.outcomeOver` and states the overage as a fact — no banner, no icon,
/// no red, no background change.
///
/// See `docs/phase-3-api-contract.md` §A1.
struct TodayHeroBlock: View {
    let snapshot: TodaySnapshot

    private var numeralColor: Color {
        snapshot.status == .overLimit ? Palette.outcomeOver : Palette.inkPrimary
    }

    /// `snapshot.remaining` is signed — negative once over. The hero floors at
    /// zero because "−3 left" is a puzzle, and the overage is stated plainly in
    /// the footnote instead.
    private var remainingDisplay: Int { max(0, snapshot.remaining) }

    private var numeralText: String {
        let prefix = snapshot.containsEstimates ? "~" : ""
        return "\(prefix)\(remainingDisplay)"
    }

    private var unitLine: String {
        remainingDisplay == 1 ? "puff left today" : "puffs left today"
    }

    /// One line carrying both remaining facts: what's been logged, and — at or
    /// past the limit — where that leaves them. Factual, never punitive.
    private var footnote: String? {
        let logged = snapshot.containsEstimates ? "about \(snapshot.count)" : "\(snapshot.count)"
        switch snapshot.status {
        case .empty:
            return nil
        case .normal, .nearLimit:
            return "\(logged) logged today"
        case .atLimit:
            return "\(logged) logged — that's today's limit"
        case .overLimit:
            return "\(logged) logged — \(abs(snapshot.remaining)) over today's limit"
        }
    }

    private var accessibilityLabel: String {
        let approx = snapshot.containsEstimates ? "about " : ""
        return "\(approx)\(remainingDisplay) \(unitLine). \(footnote ?? "")"
    }

    var body: some View {
        VStack(spacing: Space.s2) {
            Text(numeralText)
                .heroNumeralFont()
                .foregroundStyle(numeralColor)

            Text(unitLine)
                .font(Typo.title2)
                .foregroundStyle(Palette.inkSecondary)

            if let footnote {
                Text(footnote)
                    .font(Typo.footnote)
                    .foregroundStyle(snapshot.status == .overLimit
                                     ? Palette.outcomeOver : Palette.inkTertiary)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }
}

#Preview("HeroBlock — states") {
    VStack(spacing: Space.s7) {
        TodayHeroBlock(snapshot: TodayState.preview(status: .empty).snapshot)
        TodayHeroBlock(snapshot: TodayState.preview(status: .normal).snapshot)
        TodayHeroBlock(snapshot: TodayState.preview(status: .nearLimit).snapshot)
        TodayHeroBlock(snapshot: TodayState.preview(status: .atLimit).snapshot)
        TodayHeroBlock(snapshot: TodayState.preview(status: .overLimit).snapshot)
    }
    .padding(Space.s5)
    .background(Palette.canvas)
}

// `TodayState.preview(status:)` always logs exact (non-estimate) entries, so
// it cannot demonstrate the `~` prefix. Construct a snapshot by hand to
// verify that treatment renders — `TodaySnapshot`'s memberwise init is public.
#Preview("HeroBlock — contains estimates (~ prefix)") {
    TodayHeroBlock(snapshot: TodaySnapshot(
        count: 12, target: 20, remaining: 8, status: .normal,
        nextTarget: 18, containsEstimates: true, canUndo: false
    ))
    .padding(Space.s5)
    .background(Palette.canvas)
}
