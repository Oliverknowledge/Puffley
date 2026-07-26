import SwiftUI
import CoreLocation

/// The opt-in + saved-Work-region controls for the Real-World Recovery Agent,
/// rendered inside Settings. Off by default; nothing senses until the person turns
/// this on AND saves their work location. Copy stays honest about the privacy
/// boundary: the location never leaves the device — only a "left work" fact is
/// derived on it. Observes the live `WorkRegionMonitor` so the region/permission
/// state updates in place.
struct AgentSettingsSection: View {
    @Binding var optedIn: Bool
    var monitor: WorkRegionMonitor
    /// Called when the toggle flips on, so the orchestrator can start sensing.
    var onEnable: () -> Void
    /// Called when the toggle flips off, so sensing stops.
    var onDisable: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            sectionLabel("Leaving-work check-ins")

            VStack(spacing: 0) {
                toggleRow
                if optedIn {
                    Divider().overlay(Palette.hairline).padding(.leading, Space.s5)
                    regionRow
                }
            }
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1))

            Text(footnote)
                .font(Typo.footnote)
                .foregroundStyle(Palette.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Space.s1)
        }
    }

    private var toggleRow: some View {
        HStack(spacing: Space.s3) {
            Image(systemName: "location.circle.fill")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Palette.primary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notice when I leave work")
                    .font(Typo.headline)
                    .foregroundStyle(Palette.inkPrimary)
                Text("Offer my prepared pause at a time that's been hard.")
                    .font(Typo.footnote)
                    .foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.s2)
            Toggle("", isOn: Binding(get: { optedIn }, set: { setOptedIn($0) }))
                .labelsHidden()
                .tint(Palette.primary)
        }
        .padding(Space.s5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Notice when I leave work")
        .accessibilityValue(optedIn ? "On" : "Off")
    }

    @ViewBuilder private var regionRow: some View {
        switch monitor.authorizationStatus {
        case .denied, .restricted:
            infoRow(icon: "exclamationmark.triangle.fill",
                    title: "Location access is off",
                    subtitle: "Turn on location for Puffley in the iOS Settings app to use this.")
        default:
            if let region = monitor.savedRegion {
                HStack(spacing: Space.s3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Palette.primary)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Work location saved")
                            .font(Typo.headline)
                            .foregroundStyle(Palette.inkPrimary)
                        Text("Puffley will notice when you leave “\(region.label)”.")
                            .font(Typo.footnote)
                            .foregroundStyle(Palette.inkTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: Space.s2)
                    Button("Remove") {
                        PuffleyHaptic.selection.perform()
                        monitor.clearSavedRegion()
                    }
                    .font(Typo.subhead)
                    .foregroundStyle(Palette.inkTertiary)
                }
                .padding(Space.s5)
                .contentShape(Rectangle())
            } else {
                Button {
                    PuffleyHaptic.selection.perform()
                    monitor.saveCurrentLocationAsWork()
                } label: {
                    HStack(spacing: Space.s3) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Palette.primary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Save my current location as work")
                                .font(Typo.headline)
                                .foregroundStyle(Palette.primary)
                            Text("Do this while you're at work.")
                                .font(Typo.footnote)
                                .foregroundStyle(Palette.inkTertiary)
                        }
                        Spacer(minLength: Space.s2)
                    }
                    .padding(Space.s5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pressable()
            }
        }
    }

    private func infoRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: Space.s3) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Palette.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.headline).foregroundStyle(Palette.inkPrimary)
                Text(subtitle).font(Typo.footnote).foregroundStyle(Palette.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.s2)
        }
        .padding(Space.s5)
    }

    private func setOptedIn(_ on: Bool) {
        optedIn = on
        if on {
            monitor.requestAuthorization()
            onEnable()
        } else {
            onDisable()
        }
    }

    private var footnote: String {
        "Your location never leaves your device — Puffley only works out a “left work” moment on the phone. You can turn this off anytime."
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(Typo.subhead)
            .foregroundStyle(Palette.inkTertiary)
            .padding(.leading, Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
