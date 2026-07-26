import SwiftUI

/// Standalone Factual / Encouraging / Minimal selector (recovery-engine contract
/// §4), bound to `RecoveryPreferences`. The orchestrator mounts it in Settings.
/// Writes the chosen mode straight through to the injected preferences and
/// reports the change so a live `RecoveryState` can refresh.
///
/// The subtitles describe the *setting*, not the user's behaviour — no claim
/// here rides on the data.
public struct RecoveryModePicker: View {
    private let preferences: RecoveryPreferences
    private let onModeChange: ((PresentationMode) -> Void)?

    @State private var selection: PresentationMode

    public init(preferences: RecoveryPreferences,
                onModeChange: ((PresentationMode) -> Void)? = nil) {
        self.preferences = preferences
        self.onModeChange = onModeChange
        _selection = State(initialValue: preferences.mode)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Text("How Puffley shows your rhythm")
                .font(Typo.subhead)
                .foregroundStyle(Palette.inkSecondary)

            ForEach(PresentationMode.allCases, id: \.self) { mode in
                SelectableCard(title: title(mode),
                               subtitle: subtitle(mode),
                               systemImage: icon(mode),
                               isSelected: selection == mode) {
                    select(mode)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func select(_ mode: PresentationMode) {
        selection = mode
        var prefs = preferences
        prefs.mode = mode
        onModeChange?(mode)
    }

    private func title(_ mode: PresentationMode) -> String {
        switch mode {
        case .factual: return "Factual"
        case .encouraging: return "Encouraging"
        case .minimal: return "Minimal"
        }
    }

    private func subtitle(_ mode: PresentationMode) -> String {
        switch mode {
        case .factual: return "Just the observation and the numbers."
        case .encouraging: return "The same facts, with a little warmth."
        case .minimal: return "No insights — only the manual delay."
        }
    }

    private func icon(_ mode: PresentationMode) -> String {
        switch mode {
        case .factual: return "text.alignleft"
        case .encouraging: return "leaf"
        case .minimal: return "minus.circle"
        }
    }
}

#if DEBUG
#Preview("ModePicker — factual") {
    RecoveryModePicker(preferences: InMemoryRecoveryPreferences(mode: .factual))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ModePicker — minimal") {
    RecoveryModePicker(preferences: InMemoryRecoveryPreferences(mode: .minimal))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("ModePicker — XXL Dynamic Type") {
    RecoveryModePicker(preferences: InMemoryRecoveryPreferences(mode: .encouraging))
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility3)
}
#endif
