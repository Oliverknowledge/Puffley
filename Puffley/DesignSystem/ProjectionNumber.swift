import SwiftUI

/// A projection numeral that **counts up** from 0 to `value` on appear
/// (`ui-spec-v2` §6, §7 steps 5–6, 8). Renders an optional `~` approximation
/// prefix, the grouped numeral (`21,900`), an optional trailing `unit`, and an
/// `EstimateBadge` when `approximate`.
///
/// Reduce Motion aware: when on, it **jumps** straight to `value` with no
/// count-up. The count-up is decorative — the final value is always reached.
public struct ProjectionNumber: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var displayed: Int = 0

    private let value: Int
    private let approximate: Bool
    private let unit: String?

    public init(value: Int, approximate: Bool = true, unit: String? = nil) {
        self.value = value
        self.approximate = approximate
        self.unit = unit
    }

    private var accessibilityText: String {
        let prefix = approximate ? "about " : ""
        let unitText = unit.map { " \($0)" } ?? ""
        return "\(prefix)\(value.formatted())\(unitText)"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            // At accessibility sizes the unit ("puffs a year") grows large and,
            // sharing a baseline row, would squeeze the hero numeral until it
            // truncated ("~21,9…"). Stacking the unit onto its own line there
            // gives the number the full width it needs.
            let numeral = HStack(alignment: .firstTextBaseline, spacing: Space.s1) {
                if approximate {
                    Text("~")
                        .font(Typo.title1)
                        .foregroundStyle(Palette.inkSecondary)
                }
                Text(displayed.formatted())
                    .heroNumeralFont()
                    .foregroundStyle(Palette.inkPrimary)
                if !dynamicTypeSize.isAccessibilitySize, let unit {
                    Text(unit)
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            if dynamicTypeSize.isAccessibilitySize, let unit {
                numeral
                Text(unit)
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkSecondary)
            } else {
                numeral
            }
            if approximate {
                EstimateBadge(isEstimate: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .task(id: value) { await runCountUp() }
    }

    /// Frame-stepped ease-out count-up. Under Reduce Motion (or a non-positive
    /// value) it sets the final value immediately.
    private func runCountUp() async {
        guard !reduceMotion, value > 0 else {
            displayed = value
            return
        }
        displayed = 0
        let duration = Motion.countUpDuration
        let start = Date()
        while true {
            let elapsed = Date().timeIntervalSince(start)
            if elapsed >= duration { break }
            let t = elapsed / duration
            let eased = 1 - pow(1 - t, 3)           // cubic ease-out
            displayed = Int((Double(value) * eased).rounded())
            try? await Task.sleep(nanoseconds: 16_000_000) // ~60fps
            if Task.isCancelled { return }
        }
        displayed = value
    }
}

#Preview("ProjectionNumber — puffs/year") {
    ProjectionNumber(value: 21_900, unit: "puffs a year")
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ProjectionNumber — exact, no unit") {
    ProjectionNumber(value: 12, approximate: false)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ProjectionNumber — accessibility5") {
    ProjectionNumber(value: 21_900, unit: "puffs a year")
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility5)
}
