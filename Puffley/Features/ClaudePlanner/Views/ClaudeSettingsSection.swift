import SwiftUI

/// The Settings data control for the Claude planner. Claude is a **built-in**
/// capability now — there is no on/off toggle — so this is just an honest note about
/// what Claude does plus a "Delete saved plan" action that clears the local plan
/// cache. The orchestrator mounts it inside Settings and wires the delete to its cache.
public struct ClaudeSettingsSection: View {
    private let onDeleteSavedPlan: () -> Void

    /// - Parameter onDeleteSavedPlan: wired to `ClaudePlanCache.clear()`.
    public init(onDeleteSavedPlan: @escaping () -> Void) {
        self.onDeleteSavedPlan = onDeleteSavedPlan
    }

    public var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("Your Claude plan")
                        .font(Typo.headline)
                        .foregroundStyle(Palette.inkPrimary)
                    Text("Claude words your own logged pattern into a plan. Only coarse, on-device figures are ever sent — never your raw history. Delete the saved plan anytime.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider().overlay(Palette.hairline)

                Button {
                    onDeleteSavedPlan()
                } label: {
                    Text("Delete saved plan")
                        .font(Typo.callout)
                        .foregroundStyle(Palette.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
#Preview("Settings section") {
    ClaudeSettingsSection(onDeleteSavedPlan: {})
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("Settings section — XXL") {
    ClaudeSettingsSection(onDeleteSavedPlan: {})
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility2)
}
#endif
