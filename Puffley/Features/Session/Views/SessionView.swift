import SwiftUI

/// Entry point for the optional vaping-session flow (contract §1, §4). Renders
/// the correct screen for `SessionState.phase` — a calm start affordance while
/// `.idle`, the live `ActiveSessionView` while `.active`, and the
/// `EndSessionView` estimate-confirm while `.confirming`.
///
/// **Views only.** Every mutation is driven through `SessionState`'s public
/// methods (`start` / `logPuff` / `requestEnd` / `confirmEnd` / `cancelEnd`) —
/// no persistence, analytics, or domain logic lives here (contract §4). Agent B
/// fills the `SessionState` stub bodies over `SessionService` in parallel.
///
/// **No mascot.** A session view shows live puff counts, so — like Today and
/// Progress — the companion character never appears here (`ui-spec-v2.md` §9).
/// **No red/orange, nothing punitive:** grouping puffs is neutral bookkeeping,
/// never framed as a lapse.
public struct SessionView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable private var state: SessionState

    public init(state: SessionState) {
        self.state = state
    }

    public var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()

            switch state.phase {
            case .idle:
                SessionStartView { state.start() }
            case .active:
                ActiveSessionView(state: state)
            case .confirming:
                EndSessionView(state: state)
            }
        }
        // Phase transitions cross-fade rather than hard-cut; Reduce Motion
        // collapses this to an instant swap (the animation is decorative).
        .animation(reduceMotion ? nil : Motion.control, value: state.phase)
    }
}

/// The `.idle` start affordance: an editorial heading, one quiet line of
/// context, and a single primary action to begin grouping puffs. No count is
/// shown yet, so this screen is calm and uncluttered.
struct SessionStartView: View {
    @State private var appeared = false
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text("Log a session")
                        .font(Typo.display)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Group a stretch of puffs together. Start when you begin and add as you go — you can estimate the total at the end.")
                        .font(Typo.bodyEmphasis)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s6)
                .pageEntrance(appeared)
            }
        }
        .safeAreaInset(edge: .bottom) {
            BottomCTABar(primaryTitle: "Start a session") {
                PuffleyHaptic.commit.perform()
                onStart()
            }
        }
        .onAppear { appeared = true }
    }
}

// MARK: - Previews

#Preview("Session — idle") {
    SessionView(state: .preview(.idle))
}

#Preview("Session — idle · AX5") {
    SessionView(state: .preview(.idle))
        .dynamicTypeSize(.accessibility5)
}

#Preview("Session — active") {
    SessionView(state: .preview(.active, puffCount: 4))
}

#Preview("Session — confirming") {
    SessionView(state: {
        let s = SessionState.preview(.active, puffCount: 4)
        s.requestEnd()
        return s
    }())
}
