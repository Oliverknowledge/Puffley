import SwiftUI

/// Large numeric entry for the baseline puff count (`ui-spec-v2` §7, step 2).
/// A big rounded numeral sits in a `surfaceSunken` well; tapping anywhere in the
/// well raises the number pad. The well gains a `primary` 1.5px border while
/// focused. Empty state shows `placeholder` in `inkTertiary`.
///
/// This is presentation only — validation/clamping stays in the caller's model
/// (baseline logic is unchanged). The number-pad keyboard is requested here.
public struct LargeNumberField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding private var text: String
    private let placeholder: String
    private let fieldLabel: String
    private var isFocused: FocusState<Bool>.Binding

    /// `fieldLabel` is what VoiceOver announces. It is separate from
    /// `placeholder` on purpose: the placeholder is the numeral "0", which
    /// says nothing about what the field wants. The caller names the quantity.
    public init(text: Binding<String>,
                placeholder: String,
                fieldLabel: String,
                isFocused: FocusState<Bool>.Binding) {
        self._text = text
        self.placeholder = placeholder
        self.fieldLabel = fieldLabel
        self.isFocused = isFocused
    }

    public var body: some View {
        ZStack {
            if text.isEmpty {
                Text(placeholder)
                    .foregroundStyle(Palette.inkTertiary)
                    .heroNumeralFont()
                    .allowsHitTesting(false)
                    // Purely a visual hint; the TextField below carries the label.
                    .accessibilityHidden(true)
            }
            TextField("", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.inkPrimary)
                .heroNumeralFont()
                .focused(isFocused)
                .tint(Palette.primary)
                .accessibilityLabel(fieldLabel)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s6)
        .padding(.horizontal, Space.s5)
        .background(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .fill(Palette.surfaceSunken)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(
                    isFocused.wrappedValue ? Palette.primary : Color.clear,
                    lineWidth: 1.5
                )
        )
        .animation(reduceMotion ? nil : Motion.control, value: isFocused.wrappedValue)
        .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .onTapGesture { isFocused.wrappedValue = true }
        // No `.accessibilityElement(children: .combine)` here. Combining folded
        // the TextField into a static parent, which stripped its text-entry
        // trait — double-tap could not open the keyboard, so the baseline step
        // (and therefore onboarding) could not be completed with VoiceOver.
    }
}

private struct LargeNumberFieldPreview: View {
    @State private var text: String
    @FocusState private var focused: Bool
    init(text: String = "") { _text = State(initialValue: text) }
    var body: some View {
        LargeNumberField(text: $text, placeholder: "0", fieldLabel: "Puffs a day", isFocused: $focused)
            .padding(Space.s5)
            .background(Palette.canvas)
    }
}

#Preview("LargeNumberField — empty") {
    LargeNumberFieldPreview()
}

#Preview("LargeNumberField — filled") {
    LargeNumberFieldPreview(text: "42")
}

#Preview("LargeNumberField — accessibility5") {
    LargeNumberFieldPreview(text: "42")
        .dynamicTypeSize(.accessibility5)
}
