import WidgetKit
import SwiftUI
import ActivityKit

/// The craving-delay Live Activity: a calm countdown on the Lock Screen and in
/// the Dynamic Island, with two equal-weight buttons — "It passed" and
/// "I vaped" — that resolve the exact craving via `ResolveCravingIntent`.
///
/// Non-punitive: the two outcomes are presented with equal visual weight; the
/// activity frames the delay as space, not a test to pass.
struct CravingDelayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CravingDelayAttributes.self) { context in
            CravingDelayLockScreenView(attributes: context.attributes)
                .padding(16)
                .activityBackgroundTint(Color(white: 0.06))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Craving", systemImage: "wind")
                        .font(.caption).foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context.attributes)
                        .font(.system(.title3, design: .rounded).monospacedDigit())
                        .foregroundStyle(.primary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    resolveButtons(cravingID: context.attributes.cravingID)
                }
            } compactLeading: {
                Image(systemName: "wind")
            } compactTrailing: {
                countdown(context.attributes)
                    .font(.caption.monospacedDigit())
                    .frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "wind")
            }
        }
    }

    private func countdown(_ a: CravingDelayAttributes) -> some View {
        Text(timerInterval: a.startedAt...a.endsAt, countsDown: true)
            .multilineTextAlignment(.trailing)
    }

    @ViewBuilder
    private func resolveButtons(cravingID: String) -> some View {
        HStack(spacing: 10) {
            Button(intent: ResolveCravingIntent(cravingID: cravingID, outcome: .resisted)) {
                Text("It passed").frame(maxWidth: .infinity)
            }
            .tint(.white)
            Button(intent: ResolveCravingIntent(cravingID: cravingID, outcome: .gaveIn)) {
                Text("I vaped").frame(maxWidth: .infinity)
            }
            .tint(.secondary)
        }
        .buttonStyle(.bordered)
        .font(.subheadline)
    }
}

/// Lock Screen / banner presentation.
private struct CravingDelayLockScreenView: View {
    let attributes: CravingDelayAttributes

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Taking a moment", systemImage: "wind")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Spacer()
                Text(timerInterval: attributes.startedAt...attributes.endsAt, countsDown: true)
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: 80, alignment: .trailing)
            }
            HStack(spacing: 10) {
                Button(intent: ResolveCravingIntent(cravingID: attributes.cravingID, outcome: .resisted)) {
                    Text("It passed").frame(maxWidth: .infinity)
                }
                .tint(.white)
                Button(intent: ResolveCravingIntent(cravingID: attributes.cravingID, outcome: .gaveIn)) {
                    Text("I vaped").frame(maxWidth: .infinity)
                }
                .tint(Color(white: 0.7))
            }
            .buttonStyle(.borderedProminent)
            .font(.subheadline.weight(.medium))
        }
    }
}
