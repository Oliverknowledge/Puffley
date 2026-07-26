import SwiftUI

/// Shows an active pre-arm (recovery-engine contract §0, §8): the risk window it
/// covers, when the reminder is set for, and a cancel affordance. Presentational
/// — it renders a `Preparation` and reports cancellation upward; the state machine
/// owns the side effects.
///
/// When no reminder could be placed (`.notificationUnavailable`), it says so
/// plainly and reassures that the manual delay still works — without ever
/// implying the delay starts by itself (contract §0).
public struct PreparedStateView: View {
    private let preparation: Preparation
    private let onCancel: () -> Void

    public init(preparation: Preparation, onCancel: @escaping () -> Void) {
        self.preparation = preparation
        self.onCancel = onCancel
    }

    private var windowLabel: String {
        RecoveryWindowFormat.label(startHour: preparation.windowStartHour,
                                   endHour: preparation.windowEndHour)
    }

    private var hasReminder: Bool { preparation.state == .scheduled }

    public var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s4) {
                Label {
                    Text(hasReminder ? "Reminder set" : "Prepared")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                } icon: {
                    Image(systemName: hasReminder ? "bell.badge.fill" : "hand.raised")
                        .foregroundStyle(Palette.primary)
                }

                Text("\(preparation.durationMinutes)-minute delay ready for \(windowLabel).")
                    .font(Typo.title2)
                    .foregroundStyle(Palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if hasReminder {
                    Text("Reminder \(preparation.targetFireDate, format: .dateTime.weekday(.wide).hour().minute()). Tapping it opens your delay to start with one tap.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Notifications are off, so there's no timed reminder — but the delay is still here whenever you want it, from the app or the Action Button.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                TertiaryButton(hasReminder ? "Cancel reminder" : "Clear") {
                    onCancel()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
#Preview("Prepared — reminder set") {
    PreparedStateView(
        preparation: Preparation(createdAt: Date(), windowStartHour: 16, windowEndHour: 18,
                                 targetFireDate: Date().addingTimeInterval(3 * 3600),
                                 durationMinutes: 5, state: .scheduled),
        onCancel: {})
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("Prepared — notification unavailable") {
    PreparedStateView(
        preparation: Preparation(createdAt: Date(), windowStartHour: 22, windowEndHour: 24,
                                 targetFireDate: Date().addingTimeInterval(3 * 3600),
                                 durationMinutes: 10, state: .notificationUnavailable),
        onCancel: {})
    .padding(Space.s5)
    .background(Palette.canvas)
}

#Preview("Prepared — XXL Dynamic Type") {
    PreparedStateView(
        preparation: Preparation(createdAt: Date(), windowStartHour: 16, windowEndHour: 18,
                                 targetFireDate: Date().addingTimeInterval(3 * 3600),
                                 durationMinutes: 5, state: .scheduled),
        onCancel: {})
    .padding(Space.s5)
    .background(Palette.canvas)
    .dynamicTypeSize(.accessibility3)
}
#endif
