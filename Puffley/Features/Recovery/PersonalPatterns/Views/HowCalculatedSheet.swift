import SwiftUI

/// The "How was this calculated?" sheet for Personal Patterns (personal-patterns
/// contract §8). Presents `PersonalPatternsCopy.howCalculatedBody()` verbatim —
/// the plain-language method plus the selection-bias caveat and the observational
/// limit. This view invents NO copy of its own and asserts nothing causal; every
/// word comes from the deterministic copy layer.
///
/// Mirrors `EvidenceSheet`'s chrome (NavigationStack over a canvas ScrollView with
/// a "Done" confirmation action) so the two "how this was calculated" surfaces feel
/// identical.
public struct HowCalculatedSheet: View {
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s5) {
                    Text(PersonalPatternsCopy.howCalculatedBody())
                        .font(Typo.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(PersonalPatternsCopy.observationalDisclaimer())
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s6)
                .padding(.bottom, Space.s8)
            }
            .background(Palette.canvas)
            .navigationTitle("How this was calculated")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Palette.primary)
                }
            }
        }
    }
}

#if DEBUG
#Preview("How calculated") {
    Color.clear.sheet(isPresented: .constant(true)) {
        HowCalculatedSheet()
    }
}

#Preview("How calculated — XXL Dynamic Type") {
    HowCalculatedSheet()
        .dynamicTypeSize(.accessibility3)
}
#endif
