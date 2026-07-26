import SwiftUI

/// The Today screen — "the screen that must be fastest" (`docs/ui-spec.md`
/// §8.4). Greeting, hero count, allowance lines, and the `+1` / `+5` log
/// buttons with an undo affordance and a retroactive-entry sheet.
///
/// **The load cloud.** ui-spec §7 originally forbade the mascot near a
/// consumption number. That rule is now scoped rather than absolute: the four
/// *expression* states still may not react to a single day's count, but this
/// screen carries `PuffleyLoadMascot`, which reads the day's load as the
/// cloud's own mass — it grows and greys as the count approaches the limit.
/// See `PuffleyLoadStage` and ui-spec §7 "The Today load cloud".
///
/// Layout technique: the greeting/hero/allowance content sits inside a
/// `ScrollView`; the log buttons, "Add earlier today", and the undo pill sit
/// in a `VStack` pinned as a sibling BELOW it, never inside the scrollable
/// region. This is the same pinned-CTA fix `OnboardingScaffold` applied
/// after Phase 2's SE regression (see that file's header comment) — Today's
/// content is short enough that it's unlikely to overflow on SE, but pinning
/// the controls makes that a guarantee rather than a hope.
///
/// Double-tap handling is undo-based, not debounced: `logSingle`/`logBatch`
/// always append (per `docs/phase-3-api-contract.md`, "no debounce, no
/// dropped taps"). This view adds no gating of its own — two rapid taps
/// reach `state` as two calls.
///
/// See `docs/phase-3-api-contract.md` §A1–A4, `docs/ui-spec.md` §8.4.
public struct TodayView: View {
    private let state: TodayState

    /// The clinician's active plan, when there is one. Passed in rather than read here
    /// so this view stays a pure function of what it is handed — and so a build with no
    /// plan renders exactly the screen it always did.
    private var continuityPlan: ContinuityPlan?

    @State private var showingRetroactiveSheet = false
    @State private var undoDismissTask: Task<Void, Never>?

    /// Drives the decorative v2 page-entrance (opacity + 12→0 offset) on first
    /// appear, degrading to instant under Reduce Motion via `pageEntrance(_:)`.
    @State private var appeared = false

    public init(state: TodayState, continuityPlan: ContinuityPlan? = nil) {
        self.state = state
        self.continuityPlan = continuityPlan
    }

    public var body: some View {
        ZStack {
            AtmosphericBackground(todaySky)

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: Space.s7) {
                        greeting
                        PuffleyLoadMascot(todayLoadStage, width: 240)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                        TodayHeroBlock(snapshot: state.snapshot)
                        tomorrowBlock
                        clinicianLine
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Space.s5)
                    .padding(.top, Space.s7)
                    .padding(.bottom, Space.s4)
                    .pageEntrance(appeared)
                }

                bottomControls
            }
        }
        .onAppear { appeared = true }
        .sheet(isPresented: $showingRetroactiveSheet) {
            TodayRetroactiveSheet { count, timestamp in
                state.addRetroactive(count: count, at: timestamp)
                showingRetroactiveSheet = false
                if state.snapshot.canUndo {
                    scheduleUndoDismiss()
                }
            }
        }
    }

    // MARK: Atmosphere

    /// Today's sky reflects the day's weather — calm under target, warmer as the
    /// allowance fills, gently overcast when over. Non-punitive: overcast is just
    /// current weather, never an alarm (`atmospheric-redesign-contract.md` §1).
    private var todaySky: Sky {
        switch state.snapshot.status {
        case .empty, .normal: .clear
        case .nearLimit:      .building
        case .atLimit:        .building
        case .overLimit:      .overcast
        }
    }

    /// Puffley carries the day's load: the cloud grows heavier and greyer the
    /// closer today's count runs to the limit, and is at its largest at or past
    /// it. Derived from the count/target ratio rather than from
    /// `snapshot.status`, so the cloud moves gradually through the day instead
    /// of jumping only at the two status thresholds.
    ///
    /// This is the deliberate exception to ui-spec §7's "never reacts to a
    /// single day's number" — see `PuffleyLoadStage` for why the exception is
    /// scoped to the cloud's mass and to this screen alone.
    private var todayLoadStage: PuffleyLoadStage {
        PuffleyLoadStage.forCount(state.snapshot.count, target: state.snapshot.target)
    }

    // MARK: Scrollable content

    private var greeting: some View {
        Text("Today")
            .font(Typo.subhead)
            .foregroundStyle(Palette.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Only tomorrow's limit lives here now. What's left today, and what's been
    /// logged, are both stated by `TodayHeroBlock` — this block previously
    /// restated the same fact a third time in a third phrasing.
    /// One quiet line saying whose plan this is.
    ///
    /// Today is the screen this person opens most, and without this there is nothing on
    /// it to show a clinician was ever involved — the numbers look like the app's own.
    /// Deliberately a statement rather than a control: it is provenance, not a feature,
    /// and the plan itself is readable in Settings.
    @ViewBuilder private var clinicianLine: some View {
        if let plan = continuityPlan,
           let clinician = ContinuityAuthority.clinicianName(plan: plan) {
            HStack(spacing: Space.s2) {
                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(Typo.caption)
                    .foregroundStyle(Palette.primary)
                    .accessibilityHidden(true)
                Text(clinicianLineText(clinician: clinician, reviewDate: plan.reviewDate))
                    .font(Typo.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    private func clinicianLineText(clinician: String, reviewDate: Date?) -> String {
        guard let reviewDate else { return "Working to \(clinician)'s plan." }
        return "Working to \(clinician)'s plan — review \(reviewDate.formatted(.dateTime.day().month(.abbreviated)))."
    }

    private var tomorrowBlock: some View {
        Text("Tomorrow: \(state.snapshot.nextTarget) puffs")
            .font(Typo.footnote)
            .foregroundStyle(Palette.inkTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    // MARK: Pinned bottom controls

    /// Pinned outside the `ScrollView` so the `+1`/`+5` buttons stay visible
    /// without scrolling at every device height, per §A3.
    private var bottomControls: some View {
        VStack(spacing: Space.s3) {
            if state.snapshot.canUndo {
                TodayUndoPill(onUndo: undoTapped)
            }

            HStack(spacing: Space.s4) {
                // The unit is on the buttons themselves. "+1" alone never said
                // what was being added, and these are the app's most-used
                // controls — the one place a missing noun costs the most.
                LogButton(kind: .increment, title: "+1 puff", action: logSingleTapped)
                LogButton(kind: .batch, title: "+5 puffs", action: logBatchTapped)
            }

            TertiaryButton("Add earlier today") {
                showingRetroactiveSheet = true
            }
        }
        .padding(.horizontal, Space.s5)
        .padding(.top, Space.s4)
        .padding(.bottom, Space.s6)
        .frame(maxWidth: .infinity)
        // The pinned log row adopts the same "floating action area" chrome as
        // `BottomCTABar` (ui-spec-v2 §5): a canvas fill with a top hairline and
        // a short upward `scrim` fade, so the scrolling count above dissolves
        // under it rather than meeting a hard edge. Kept as a sibling BELOW the
        // ScrollView (never inside it) so the +1/+5 buttons stay reachable
        // without scrolling on SE — the invariant TodayOverflowRegressionTests
        // guards.
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                Palette.canvas
                Rectangle()
                    .fill(Palette.hairline)
                    .frame(height: 1)
            }
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Palette.scrim, .clear],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .frame(height: Space.s4)
                .offset(y: -Space.s4)
                .allowsHitTesting(false)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .animation(.default, value: state.snapshot.canUndo)
    }

    // MARK: Actions

    private func logSingleTapped() {
        // No haptic here: `LogButton` owns the commit haptic for every tap
        // (its "commit-ness" is definitional). Firing one at the call site too
        // would double-buzz the app's most-used action (`ui-spec-v2` §6).
        state.logSingle()
        scheduleUndoDismiss()
    }

    private func logBatchTapped() {
        state.logBatch()
        scheduleUndoDismiss()
    }

    private func undoTapped() {
        undoDismissTask?.cancel()
        undoDismissTask = nil
        state.undo()
    }

    /// This view owns the 5-second undo auto-dismiss window (per
    /// `docs/phase-3-api-contract.md` §A1: "A owns this timer"). Each log
    /// cancels and restarts the window, so two logs in quick succession keep
    /// the pill up for 5 seconds from the *last* one, pointed at the most
    /// recent entry — matching `TodayState.undo()`'s "most recent entry"
    /// semantics.
    private func scheduleUndoDismiss() {
        undoDismissTask?.cancel()
        undoDismissTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            state.clearUndo()
        }
    }
}

// MARK: - Previews

#Preview("Today — empty, 320pt") {
    TodayView(state: .preview(status: .empty))
        .frame(width: 320)
}

#Preview("Today — empty, 440pt") {
    TodayView(state: .preview(status: .empty))
        .frame(width: 440)
}

#Preview("Today — normal, 320pt") {
    TodayView(state: .preview(status: .normal))
        .frame(width: 320)
}

#Preview("Today — normal, 440pt") {
    TodayView(state: .preview(status: .normal))
        .frame(width: 440)
}

#Preview("Today — nearLimit, 320pt") {
    TodayView(state: .preview(status: .nearLimit))
        .frame(width: 320)
}

#Preview("Today — nearLimit, 440pt") {
    TodayView(state: .preview(status: .nearLimit))
        .frame(width: 440)
}

#Preview("Today — atLimit, 320pt") {
    TodayView(state: .preview(status: .atLimit))
        .frame(width: 320)
}

#Preview("Today — atLimit, 440pt") {
    TodayView(state: .preview(status: .atLimit))
        .frame(width: 440)
}

#Preview("Today — overLimit, 320pt") {
    TodayView(state: .preview(status: .overLimit))
        .frame(width: 320)
}

#Preview("Today — overLimit, 440pt") {
    TodayView(state: .preview(status: .overLimit))
        .frame(width: 440)
}

#Preview("Today — with undo pill") {
    TodayView(state: .preview(status: .normal, canUndo: true))
        .frame(width: 375)
}

#Preview("Today — iPhone SE (375×667), buttons must stay visible") {
    TodayView(state: .preview(status: .normal))
        .frame(width: 375, height: 667)
}

#Preview("Today — Dynamic Type XXL") {
    TodayView(state: .preview(status: .normal))
        .frame(width: 375)
        .dynamicTypeSize(.xxxLarge)
}
