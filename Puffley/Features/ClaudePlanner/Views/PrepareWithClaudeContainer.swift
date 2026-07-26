import SwiftUI

/// The single view the orchestrator presents to run the whole "Prepare with
/// Claude" flow (claude-planner-api-contract §9). It switches on
/// `ClaudePlannerState.phase` so consent, loading, result, and fallback all live
/// behind one presentation:
///
/// - `.needsConsent` → the disclosure sheet (§7)
/// - `.loading` → the calm loading view
/// - `.result` / `.fallback` → the hero result view (which renders the fallback
///   message itself)
/// - `.unavailable` → an inert, safe empty state (the caller normally never
///   offers the entry here)
///
/// The request is kicked off `onAppear`; `requestPlan()` gates on consent, so an
/// already-consented user goes straight to loading while a first-timer sees the
/// disclosure.
public struct PrepareWithClaudeContainer: View {
    private let state: ClaudePlannerState
    private let onPrepareReminder: () -> Void
    private let onStartDelay: () -> Void
    private let onDismiss: () -> Void

    /// - Parameters:
    ///   - onPrepareReminder: routes to the existing consented pre-arm.
    ///   - onStartDelay: starts a manual delay now.
    ///   - onDismiss: dismisses the flow without saving.
    public init(state: ClaudePlannerState,
                onPrepareReminder: @escaping () -> Void,
                onStartDelay: @escaping () -> Void,
                onDismiss: @escaping () -> Void) {
        self.state = state
        self.onPrepareReminder = onPrepareReminder
        self.onStartDelay = onStartDelay
        self.onDismiss = onDismiss
    }

    public var body: some View {
        Group {
            switch state.phase {
            case .needsConsent:
                PrepareWithClaudeDisclosureSheet(
                    onAllow: { state.grantConsent() },
                    onDecline: {
                        state.declineConsent()
                        onDismiss()
                    })
            case .loading:
                PrepareWithClaudeLoadingView()
            case .result, .fallback:
                ClaudePlanResultView(state: state,
                                     onPrepareReminder: onPrepareReminder,
                                     onStartDelay: onStartDelay,
                                     onDismiss: onDismiss)
            case .unavailable:
                unavailableContent
            }
        }
        .onAppear { state.requestPlan() }
    }

    private var unavailableContent: some View {
        VStack(spacing: Space.s4) {
            Spacer(minLength: Space.s7)
            Text("There isn't a clear enough pattern to build a plan yet.")
                .font(Typo.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            TertiaryButton("Start a delay now") { onStartDelay() }
            Spacer(minLength: Space.s7)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.s5)
        .background(Palette.canvas)
    }
}

#if DEBUG
#Preview("Container — needs consent") {
    Color.clear.sheet(isPresented: .constant(true)) {
        PrepareWithClaudeContainer(state: .preview(.needsConsent),
                                   onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Container — loading") {
    Color.clear.sheet(isPresented: .constant(true)) {
        PrepareWithClaudeContainer(state: .preview(.loading),
                                   onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}

#Preview("Container — unavailable") {
    Color.clear.sheet(isPresented: .constant(true)) {
        PrepareWithClaudeContainer(state: .preview(.minimalUnavailable),
                                   onPrepareReminder: {}, onStartDelay: {}, onDismiss: {})
    }
}
#endif
