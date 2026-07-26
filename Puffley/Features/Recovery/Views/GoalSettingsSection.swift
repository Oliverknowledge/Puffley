import SwiftUI

/// The optional goal control in Settings: pick what you're working toward, set a
/// date when the mode needs one, and reach free NHS quit support. Additive — like
/// the other injected Settings sections; leaving it out changes nothing.
struct GoalSettingsSection: View {
    @Binding var goal: RecoveryGoal
    var onOpenSupport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            sectionLabel("Your goal")

            VStack(spacing: 0) {
                ForEach(Array(RecoveryGoalMode.allCases.enumerated()), id: \.element.id) { index, mode in
                    modeRow(mode)
                    if index < RecoveryGoalMode.allCases.count - 1 {
                        Divider().overlay(Palette.hairline).padding(.leading, Space.s5)
                    }
                }
                if goal.mode == .zeroByDate || goal.mode == .relapsePrevention {
                    Divider().overlay(Palette.hairline).padding(.leading, Space.s5)
                    datePickerRow
                }
            }
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))

            Button(action: onOpenSupport) {
                HStack(spacing: Space.s3) {
                    Image(systemName: "cross.case")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Palette.primary).frame(width: 28)
                    Text("Free NHS help to quit")
                        .font(Typo.headline).foregroundStyle(Palette.primary)
                    Spacer(minLength: Space.s2)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.inkTertiary)
                }
                .padding(Space.s5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text("Puffley offers behavioural support, not medical treatment. Your goal is self-reported.")
                .font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true).padding(.leading, Space.s1)
        }
    }

    private func modeRow(_ mode: RecoveryGoalMode) -> some View {
        Button {
            PuffleyHaptic.selection.perform()
            goal.mode = mode
            if (mode == .zeroByDate || mode == .relapsePrevention) && goal.targetDate == nil {
                goal.targetDate = mode == .relapsePrevention ? Date() : Calendar.current.date(byAdding: .day, value: 28, to: Date())
            }
        } label: {
            HStack(spacing: Space.s3) {
                Image(systemName: goal.mode == mode ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(goal.mode == mode ? Palette.primary : Palette.inkTertiary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title).font(Typo.headline).foregroundStyle(Palette.inkPrimary)
                    Text(mode.subtitle).font(Typo.footnote).foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Space.s2)
            }
            .padding(Space.s5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(goal.mode == mode ? [.isSelected] : [])
    }

    private var datePickerRow: some View {
        DatePicker(
            goal.mode == .zeroByDate ? "Quit day" : "Day you stopped",
            selection: Binding(get: { goal.targetDate ?? Date() }, set: { goal.targetDate = $0 }),
            displayedComponents: .date)
            .datePickerStyle(.compact)
            .tint(Palette.primary)
            .font(Typo.headline)
            .padding(Space.s5)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(Typo.subhead).foregroundStyle(Palette.inkTertiary)
            .padding(.leading, Space.s1).frame(maxWidth: .infinity, alignment: .leading)
    }
}
