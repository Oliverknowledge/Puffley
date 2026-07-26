import SwiftUI

/// The live `.active` session screen (contract §1). Shows wall-clock elapsed
/// time (a pure function of `startedAt` + the clock — no accumulated ticks),
/// the live in-session `puffCount`, a prominent **add-puff** control, and an
/// **End session** action.
///
/// Everything routes through `SessionState`: the add control calls `logPuff()`,
/// "End session" calls `requestEnd()`. **No mascot** (a live puff count is on
/// screen) and **no red/orange** — adding a puff is neutral, never a lapse.
struct ActiveSessionView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: SessionState

    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s7) {
                    header
                    elapsedBlock
                    countBlock
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s6)
                .pageEntrance(appeared)
            }
        }
        .safeAreaInset(edge: .bottom) {
            addAndEndBar
        }
        .onAppear { appeared = true }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Session in progress")
                .font(Typo.display)
                .foregroundStyle(Palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Add each puff as you go. End the session when you're done.")
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Wall-clock elapsed, recomputed each second from `SessionState.elapsed`.
    /// `TimelineView(.periodic)` is a clock, not decorative motion — it is left
    /// running under Reduce Motion (the digits simply update in place).
    private var elapsedBlock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("Elapsed")
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkSecondary)
                Text(Self.formatted(state.elapsed(now: context.date)))
                    .font(Typo.title1)
                    .monospacedDigit()
                    .foregroundStyle(Palette.inkPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Elapsed \(Self.spokenDuration(state.elapsed(now: context.date)))")
        }
    }

    private var countBlock: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text("This session")
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Text("\(state.puffCount)")
                    .heroNumeralFont()
                    .foregroundStyle(Palette.inkPrimary)
                Text(state.puffCount == 1 ? "puff" : "puffs")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This session: \(state.puffCount) \(state.puffCount == 1 ? "puff" : "puffs")")
    }

    /// Add-puff hero + End session beneath, pinned above the home indicator.
    private var addAndEndBar: some View {
        VStack(spacing: Space.s2) {
            LogButton(kind: .increment, title: "Add a puff") {
                PuffleyHaptic.selection.perform()
                state.logPuff()
            }
            .pressable()
            .accessibilityHint("Adds one puff to this session")

            SecondaryButton("End session") {
                PuffleyHaptic.commit.perform()
                state.requestEnd()
            }
        }
        .padding(.horizontal, Space.s5)
        .padding(.top, Space.s4)
        .padding(.bottom, Space.s2)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                Palette.canvas
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    // MARK: Formatting

    /// `M:SS` under an hour, `H:MM:SS` at or above one hour.
    static func formatted(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    /// A spoken duration for VoiceOver ("2 minutes, 5 seconds").
    static func spokenDuration(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) hour\(h == 1 ? "" : "s")") }
        if m > 0 { parts.append("\(m) minute\(m == 1 ? "" : "s")") }
        parts.append("\(s) second\(s == 1 ? "" : "s")")
        return parts.joined(separator: ", ")
    }
}

// MARK: - Previews

#Preview("Active — 4 puffs") {
    ZStack {
        Palette.canvas.ignoresSafeArea()
        ActiveSessionView(state: .preview(.active, puffCount: 4))
    }
}

#Preview("Active — 0 puffs") {
    ZStack {
        Palette.canvas.ignoresSafeArea()
        ActiveSessionView(state: .preview(.active, puffCount: 0))
    }
}

#Preview("Active — AX5") {
    ZStack {
        Palette.canvas.ignoresSafeArea()
        ActiveSessionView(state: .preview(.active, puffCount: 4))
    }
    .dynamicTypeSize(.accessibility5)
}
