import SwiftUI

/// "Cravings delayed this week" card (contract §2, presentation by Agent A).
/// Reads a derived `CravingWeekMetrics` — it never computes anything itself.
///
/// Reports two calm, factual lines: how many cravings passed after a delay this
/// week, and the minutes of space that created. At zero it shows a neutral
/// empty line — **never punitive**, and "I vaped" is never framed as failure
/// anywhere. Sits in the craving channel, so the accent colour is used sparingly
/// for the icon only (`ui-spec-v2.md` §2 reserves accent for that channel).
struct CravingsDelayedCard: View {
    let metrics: CravingWeekMetrics

    private var isEmpty: Bool { metrics.cravingsDelayed == 0 }

    var body: some View {
        BaseCard {
            VStack(alignment: .leading, spacing: Space.s3) {
                Label {
                    Text("Cravings delayed")
                        .font(Typo.subhead)
                        .foregroundStyle(Palette.inkSecondary)
                } icon: {
                    Image(systemName: "hourglass")
                        .foregroundStyle(Palette.accent)
                }
                .font(Typo.subhead)

                if isEmpty {
                    Text("No cravings delayed yet this week.")
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Every delay you start will show up here.")
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(passedLine)
                        .font(Typo.title2)
                        .foregroundStyle(Palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(spaceLine)
                        .font(Typo.footnote)
                        .foregroundStyle(Palette.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var passedLine: String {
        let n = metrics.cravingsDelayed
        return "\(n) craving\(n == 1 ? "" : "s") passed after a delay this week."
    }

    private var spaceLine: String {
        let m = metrics.minutesOfSpace
        return "You created \(m) minute\(m == 1 ? "" : "s") of space this week."
    }

    private var accessibilityLabel: String {
        if isEmpty {
            return "Cravings delayed. No cravings delayed yet this week. Every delay you start will show up here."
        }
        return "Cravings delayed. \(passedLine) \(spaceLine)"
    }
}

// MARK: - Previews

#Preview("CravingsDelayed — several") {
    CravingsDelayedCard(metrics: CravingWeekMetrics(cravingsDelayed: 5, minutesOfSpace: 63))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("CravingsDelayed — one (singular)") {
    CravingsDelayedCard(metrics: CravingWeekMetrics(cravingsDelayed: 1, minutesOfSpace: 1))
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("CravingsDelayed — empty") {
    CravingsDelayedCard(metrics: .empty)
        .padding(Space.s5)
        .background(Palette.canvas)
}

#Preview("CravingsDelayed — AX5") {
    CravingsDelayedCard(metrics: CravingWeekMetrics(cravingsDelayed: 5, minutesOfSpace: 63))
        .padding(Space.s5)
        .background(Palette.canvas)
        .dynamicTypeSize(.accessibility5)
}
