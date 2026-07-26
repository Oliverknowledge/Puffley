import SwiftUI

/// A lightweight signpost to evidence-based UK stop-smoking support. Puffley is
/// behavioural support that sits *alongside* real cessation services — never a
/// replacement for them. This surface makes no clinical claim, recommends no
/// medication, and offers no dosing: it simply points to the free NHS help that
/// works, so the person can reach a human. Mirrors the calm crisis-resource style.
struct CessationSupportView: View {
    var onClose: (() -> Void)? = nil

    private struct Resource: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let systemImage: String
        let action: Action
        enum Action { case url(String); case phone(String) }
    }

    private let resources: [Resource] = [
        Resource(title: "NHS Quit Smoking",
                 detail: "Free tools, an app, and a personal quit plan from the NHS Better Health service.",
                 systemImage: "cross.case", action: .url("https://www.nhs.uk/better-health/quit-smoking/")),
        Resource(title: "Your local pharmacy",
                 detail: "Most pharmacists offer a free stop-smoking service and can talk you through your options.",
                 systemImage: "cross.vial", action: .url("https://www.nhs.uk/nhs-services/pharmacies/")),
        Resource(title: "Talk to your GP",
                 detail: "Your GP can refer you to local stop-smoking support and discuss what might help.",
                 systemImage: "stethoscope", action: .url("https://www.nhs.uk/nhs-services/gps/")),
        Resource(title: "National Smokefree Helpline",
                 detail: "Free adviser support, Mon–Fri. 0300 123 1044.",
                 systemImage: "phone", action: .phone("0300 123 1044")),
    ]

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s6) {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Text("Free NHS help to quit")
                            .font(Typo.display)
                            .foregroundStyle(Palette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Puffley is here alongside these — not instead of them. If you want real, evidence-based support to stop, this is where to find it.")
                            .font(Typo.bodyEmphasis)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(spacing: Space.s3) {
                        ForEach(resources) { resource in
                            resourceRow(resource)
                        }
                    }

                    Text("Puffley offers behavioural support and doesn't provide medical treatment or advice.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let onClose {
                        TertiaryButton("Close") { onClose() }
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s5)
                .padding(.top, Space.s7)
                .padding(.bottom, Space.s8)
            }
        }
    }

    @ViewBuilder
    private func resourceRow(_ resource: Resource) -> some View {
        let content = HStack(alignment: .top, spacing: Space.s3) {
            Image(systemName: resource.systemImage)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Palette.primary)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(resource.title).font(Typo.headline).foregroundStyle(Palette.inkPrimary)
                Text(resource.detail).font(Typo.footnote).foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.forward")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.inkTertiary)
        }
        .padding(Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(Rectangle())

        switch resource.action {
        case .url(let s):
            if let url = URL(string: s) { Link(destination: url) { content }.buttonStyle(.plain) }
        case .phone(let number):
            if let url = URL(string: "tel:\(number.replacingOccurrences(of: " ", with: ""))") {
                Link(destination: url) { content }.buttonStyle(.plain)
            }
        }
    }
}

#if DEBUG
#Preview("Cessation support") { CessationSupportView(onClose: {}) }
#endif
