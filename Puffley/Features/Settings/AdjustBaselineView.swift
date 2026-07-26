import SwiftUI

/// Adjust-baseline UI (contract §4, "Agent A"). Lets the user pick a new
/// baseline and shows a clear **before/after** preview: today's target (which
/// the change never touches) versus the first target the new baseline produces
/// tomorrow. Changing the baseline affects **future targets only** — history is
/// preserved.
///
/// **Presentation only.** The before/after numbers come straight from
/// `AdjustBaseline.preview(...)`; this view never writes to any store. Confirm
/// hands the chosen baseline to `onConfirm` (the orchestrator injects the
/// persistence call); Cancel mutates nothing.
public struct AdjustBaselineView: View {
    @Environment(\.dismiss) private var dismiss

    private let currentPlan: TaperPlan
    private let onConfirm: (Int) -> Void
    private let onCancel: () -> Void

    /// Captured once so the before/after preview is stable across the edit
    /// session rather than drifting with wall-clock time mid-interaction.
    @State private var now = Date()
    @State private var newBaseline: Int
    @State private var appeared = false

    private let range = 1...500

    public init(currentPlan: TaperPlan,
                onConfirm: @escaping (Int) -> Void,
                onCancel: @escaping () -> Void = {}) {
        self.currentPlan = currentPlan
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _newBaseline = State(initialValue: Self.clamp(Int(currentPlan.anchorValue.rounded()), to: 1...500))
    }

    private var currentBaseline: Int {
        Self.clamp(Int(currentPlan.anchorValue.rounded()), to: range)
    }

    private var preview: (todayTarget: Int, tomorrowNewTarget: Int) {
        AdjustBaseline.preview(current: currentPlan, newBaseline: newBaseline, now: now, calendar: .current)
    }

    public var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    header
                    baselineEditor
                    beforeAfter
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s6)
                .pageEntrance(appeared)
            }
        }
        .safeAreaInset(edge: .bottom) {
            BottomCTABar(primaryTitle: "Save new baseline",
                         isEnabled: newBaseline != currentBaseline) {
                PuffleyHaptic.commit.perform()
                onConfirm(newBaseline)
            } secondary: {
                TertiaryButton("Cancel") {
                    onCancel()
                    dismiss()
                }
            }
        }
        .onAppear { appeared = true }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Your starting number")
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("The number Puffley counts down from. Changing it affects future limits only — your history stays exactly as it is.")
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var baselineEditor: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("New starting number")
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)

            HStack(spacing: Space.s4) {
                stepperButton(system: "minus", enabled: newBaseline > range.lowerBound) {
                    setBaseline(newBaseline - 1)
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                    Text("\(newBaseline)")
                        .heroNumeralFont()
                        .foregroundStyle(Palette.inkPrimary)
                    Text("a day")
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("New baseline \(newBaseline) a day")
                Spacer(minLength: 0)
                stepperButton(system: "plus", enabled: newBaseline < range.upperBound) {
                    setBaseline(newBaseline + 1)
                }
            }
            .padding(.vertical, Space.s5)
            .padding(.horizontal, Space.s5)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(Palette.surfaceSunken)
            )

            Text("Currently \(currentBaseline) a day.")
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
        }
    }

    /// The before/after: today's target is unchanged; tomorrow adopts the new
    /// baseline. Both numbers come from `AdjustBaseline.preview`.
    private var beforeAfter: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("What changes")
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)

            HStack(spacing: Space.s4) {
                StatTile(label: "Today",
                         value: "\(preview.todayTarget)",
                         context: "Unchanged")
                StatTile(label: "From tomorrow",
                         value: "\(preview.tomorrowNewTarget)",
                         context: "New target")
            }

            Text("Every day up to today keeps the target it already had.")
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Controls

    private func stepperButton(system: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            PuffleyHaptic.selection.perform()
            action()
        } label: {
            Image(systemName: system)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.primary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.surface))
                .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .pressable()
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(system == "minus" ? "Decrease baseline" : "Increase baseline")
    }

    private func setBaseline(_ value: Int) {
        newBaseline = Self.clamp(value, to: range)
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

// MARK: - Previews

private func previewPlan(baseline: Double) -> TaperPlan {
    let anchor = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
    return TaperPlan(anchorValue: baseline,
                     anchorDate: Calendar.current.startOfDay(for: anchor),
                     weeklyReductionRate: 0.10,
                     floorTarget: 1)
}

#Preview("AdjustBaseline — default") {
    AdjustBaselineView(currentPlan: previewPlan(baseline: 20), onConfirm: { _ in })
}

#Preview("AdjustBaseline — AX5") {
    AdjustBaselineView(currentPlan: previewPlan(baseline: 20), onConfirm: { _ in })
        .dynamicTypeSize(.accessibility5)
}
