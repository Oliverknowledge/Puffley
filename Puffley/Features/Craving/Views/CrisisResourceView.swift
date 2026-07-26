import SwiftUI

/// Shown when the on-device screener or Claude flags explicit self-harm
/// (craving-understanding contract §6, U4). Suppresses ALL craving coaching and
/// offers locale-appropriate resources. The copy NEVER claims Puffley detected,
/// assessed, or can manage a crisis — it only offers support.
struct CrisisResourceView: View {
    @Bindable var state: CravingState

    private let resources = CrisisResources.current()
    @State private var appeared = false

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            FittingScrollView {
                VStack(spacing: Space.s6) {
                    Spacer(minLength: Space.s7)

                    VStack(spacing: Space.s3) {
                        Text("You deserve support right now.")
                            .font(Typo.title1)
                            .foregroundStyle(Palette.inkPrimary)
                            .multilineTextAlignment(.center)
                        Text("If this feels bigger than a craving, please reach out — these people are here to help, any time.")
                            .font(Typo.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, Space.s5)

                    VStack(spacing: Space.s3) {
                        ForEach(resources) { resource in
                            resourceRow(resource)
                        }
                    }
                    .padding(.horizontal, Space.s5)

                    Spacer(minLength: Space.s4)

                    TertiaryButton("Back") {
                        PuffleyHaptic.selection.perform()
                        state.dismissCrisisResources()
                    }
                    .padding(.horizontal, Space.s5)
                    .padding(.bottom, Space.s6)
                }
                .pageEntrance(appeared)
            }
        }
        .onAppear { appeared = true }
    }

    @ViewBuilder private func resourceRow(_ r: CrisisResource) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(r.name).font(Typo.headline).foregroundStyle(Palette.inkPrimary)
            Text(r.detail).font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.s4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(action(r))
        .accessibilityElement(children: .combine)
    }

    /// A tap target that dials or texts, when the resource has one. Best-effort; on a
    /// device without telephony it simply does nothing.
    @ViewBuilder private func action(_ r: CrisisResource) -> some View {
        if let tel = r.telNumber, let url = URL(string: "tel://\(tel)") {
            Link(destination: url) { Color.clear }.accessibilityLabel("Call \(r.name)")
        } else if let sms = r.smsNumber, let url = URL(string: "sms:\(sms)&body=\(r.smsBody ?? "")") {
            Link(destination: url) { Color.clear }.accessibilityLabel("Text \(r.name)")
        }
    }
}

#Preview("Crisis — 320pt") {
    CrisisResourceView(state: .preview(.recommendation)).frame(width: 320)
}
