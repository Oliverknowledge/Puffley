import SwiftUI

/// "Add earlier today" sheet: a number field (count ≥ 1) and a time picker
/// constrained so the user cannot pick a future time.
///
/// Validation split per `docs/phase-3-api-contract.md` §A4: this view
/// validates `count >= 1` locally (the confirm control disables otherwise);
/// `TodayState.addRetroactive` clamps the timestamp to `[startOfToday, now]`
/// on the state side, so the picker's upper bound here is a UX courtesy, not
/// the source of truth.
///
/// Keyboard-safety: the root column is a plain `VStack` (no
/// `.ignoresSafeArea(.keyboard)`), so it shrinks and rises with the number
/// pad — same mechanism as `OnboardingScaffold` — and the confirm button
/// never ends up underneath the pad.
struct TodayRetroactiveSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var countText: String = "1"
    @State private var selectedTime: Date = Date()

    let onConfirm: (Int, Date) -> Void

    private var validatedCount: Int? {
        guard let value = Int(countText), value >= 1 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.s6) {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("How many?")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                    TextField("1", text: $countText)
                        .keyboardType(.numberPad)
                        .font(Typo.title1)
                        .foregroundStyle(Palette.inkPrimary)
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .padding(.vertical, Space.s3)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                .fill(Palette.surfaceSunken)
                        )
                    if countText.isEmpty == false && validatedCount == nil {
                        Text("Enter a number of 1 or more.")
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.outcomeOver)
                    }
                }

                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("When?")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                    DatePicker(
                        "Time",
                        selection: $selectedTime,
                        in: ...Date(),
                        displayedComponents: .hourAndMinute
                    )
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                }

                Spacer(minLength: 0)

                PrimaryButton("Add", isEnabled: validatedCount != nil) {
                    guard let count = validatedCount else { return }
                    PuffleyHaptic.commit.perform()
                    onConfirm(count, selectedTime)
                }
            }
            .padding(.horizontal, Space.s5)
            .padding(.top, Space.s5)
            .padding(.bottom, Space.s6)
            .background(Palette.canvas.ignoresSafeArea())
            .navigationTitle("Add earlier today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

#Preview("RetroactiveSheet") {
    TodayRetroactiveSheet(onConfirm: { _, _ in })
}
