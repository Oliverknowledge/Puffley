import SwiftUI

/// Today's actual count vs today's limit, as two `StatTile`s side by side.
///
/// Deliberately its own view — separate from the mascot greeting — so a
/// `grep` for "mascot in the same row/stack as a number" finds nothing:
/// `ReflectionView` never nests `PuffleyMascot` inside this container, per
/// `docs/ui-spec.md` §7 ("Anywhere near a consumption number").
///
/// See `docs/phase-4-api-contract.md` "Agent A — Reflection UI".
struct ReflectionStatsRow: View {
    let actual: Int
    let target: Int
    let containsEstimates: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Side by side at normal sizes; at accessibility sizes each tile needs
        // the full width so labels like "Today's limit" don't wrap mid-word,
        // so the row switches to a vertical stack.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s4))
            : AnyLayout(HStackLayout(spacing: Space.s4))
        layout {
            StatTile(label: "Logged today", value: actualValue)
                .frame(maxWidth: .infinity)
            StatTile(label: "Today's limit", value: "\(target)")
                .frame(maxWidth: .infinity)
        }
    }

    /// `~` prefix when today's total includes an estimate, per §1's
    /// "Data-honesty treatment" — the numeral itself carries the signal,
    /// not colour alone.
    private var actualValue: String {
        containsEstimates ? "~\(actual)" : "\(actual)"
    }
}

#Preview("ReflectionStatsRow — exact") {
    ReflectionStatsRow(actual: 8, target: 12, containsEstimates: false)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ReflectionStatsRow — estimated") {
    ReflectionStatsRow(actual: 8, target: 12, containsEstimates: true)
        .padding(Space.s5)
        .background(Palette.canvas)
}
