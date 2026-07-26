import SwiftUI

/// The `.confirming` end-of-session screen (contract §1). The user confirms or
/// edits the session's **estimated total**, which is never allowed below the
/// puffs already logged (`SessionState.requestEnd` seeds
/// `estimatedTotal = max(estimatedTotal, puffCount)` and this screen enforces
/// the floor). Confirm calls `confirmEnd()`; "Keep going" calls `cancelEnd()`
/// and returns to the active session — it mutates nothing.
///
/// When the total exceeds what was logged, the extra is written by Agent B as a
/// single estimated `PuffEntry`, so the number here carries the `~` /
/// `EstimateBadge` treatment. When the total equals the logged count, nothing
/// extra is written and the number reads as exact. **No red/orange, no mascot.**
struct EndSessionView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var state: SessionState

    @State private var appeared = false

    /// The total exceeds the logged puffs, so a delta estimate will be written.
    private var isEstimated: Bool { state.estimatedTotal > state.puffCount }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s7) {
                    header
                    totalEditor
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s6)
                .pageEntrance(appeared)
            }
        }
        .safeAreaInset(edge: .bottom) {
            BottomCTABar(primaryTitle: "Save session") {
                PuffleyHaptic.commit.perform()
                state.confirmEnd()
            } secondary: {
                TertiaryButton("Keep going") {
                    state.cancelEnd()
                }
            }
        }
        .onAppear { appeared = true }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("How many in total?")
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(loggedLine)
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var loggedLine: String {
        let n = state.puffCount
        let noun = n == 1 ? "puff" : "puffs"
        return "You added \(n) \(noun) during this session. If the real total was higher, adjust it below — otherwise just save."
    }

    /// A `surfaceSunken` well: a minus/plus stepper flanking the hero total,
    /// with the `~` estimate treatment when the total is above the logged count.
    private var totalEditor: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s4) {
                stepperButton(system: "minus", enabled: state.estimatedTotal > state.puffCount) {
                    setTotal(state.estimatedTotal - 1)
                }

                Spacer(minLength: 0)

                HStack(alignment: .firstTextBaseline, spacing: Space.s1) {
                    if isEstimated {
                        Text("~")
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Text("\(state.estimatedTotal)")
                        .heroNumeralFont()
                        .foregroundStyle(Palette.inkPrimary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Total \(isEstimated ? "about " : "")\(state.estimatedTotal)")

                Spacer(minLength: 0)

                stepperButton(system: "plus", enabled: true) {
                    setTotal(state.estimatedTotal + 1)
                }
            }
            .padding(.vertical, Space.s5)
            .padding(.horizontal, Space.s5)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(Palette.surfaceSunken)
            )

            // Honest data treatment: only shown while an estimated delta exists.
            HStack(spacing: Space.s2) {
                EstimateBadge(isEstimate: isEstimated)
                if isEstimated {
                    Text("The \(state.estimatedTotal - state.puffCount) extra will be saved as an estimate.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(reduceMotion ? nil : Motion.control, value: isEstimated)
        }
    }

    /// A 44pt circular stepper control. Disabled (never below `puffCount`) reads
    /// via the shared button opacity treatment.
    private func stepperButton(system: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            PuffleyHaptic.selection.perform()
            action()
        } label: {
            Image(systemName: system)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.primary)
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(Palette.surface)
                )
                .overlay(
                    Circle().strokeBorder(Palette.hairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pressable()
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(system == "minus" ? "Decrease total" : "Increase total")
    }

    /// Clamps to the logged floor — the total can never drop below what was
    /// actually logged (contract §1).
    private func setTotal(_ value: Int) {
        state.estimatedTotal = max(state.puffCount, value)
    }
}

// MARK: - Previews

@MainActor
private func confirmingPreview(puffCount: Int, total: Int) -> SessionState {
    let s = SessionState.preview(.active, puffCount: puffCount)
    s.requestEnd()
    s.estimatedTotal = total
    return s
}

#Preview("End — exact (total == logged)") {
    ZStack {
        Palette.canvas.ignoresSafeArea()
        EndSessionView(state: confirmingPreview(puffCount: 4, total: 4))
    }
}

#Preview("End — estimated (total > logged)") {
    ZStack {
        Palette.canvas.ignoresSafeArea()
        EndSessionView(state: confirmingPreview(puffCount: 4, total: 7))
    }
}

#Preview("End — AX5") {
    ZStack {
        Palette.canvas.ignoresSafeArea()
        EndSessionView(state: confirmingPreview(puffCount: 4, total: 7))
    }
    .dynamicTypeSize(.accessibility5)
}
