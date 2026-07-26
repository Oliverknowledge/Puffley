import WidgetKit
import SwiftUI
import ActivityKit

/// The vaping-session Live Activity: elapsed time and the running puff count,
/// with a single "Add a puff" button (`LogPuffIntent`, which stamps the puff
/// onto the active session). Calm and neutral — a session is tracked, never
/// judged.
struct VapeSessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VapeSessionAttributes.self) { context in
            VapeSessionLockScreenView(attributes: context.attributes, state: context.state)
                .padding(16)
                .activityBackgroundTint(Color(white: 0.06))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Session", systemImage: "timer")
                        .font(.caption).foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.puffCount) puffs")
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Button(intent: LogPuffIntent()) {
                        Label("Add a puff", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            } compactLeading: {
                Image(systemName: "timer")
            } compactTrailing: {
                Text("\(context.state.puffCount)")
                    .font(.caption.monospacedDigit())
            } minimal: {
                Image(systemName: "timer")
            }
        }
    }
}

private struct VapeSessionLockScreenView: View {
    let attributes: VapeSessionAttributes
    let state: VapeSessionAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Session in progress", systemImage: "timer")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Spacer()
                Text(attributes.startedAt, style: .timer)
                    .font(.system(.title3, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: 70, alignment: .trailing)
            }
            HStack {
                Text("\(state.puffCount) puffs")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button(intent: LogPuffIntent()) {
                    Label("Add a puff", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .font(.subheadline.weight(.medium))
            }
        }
    }
}
