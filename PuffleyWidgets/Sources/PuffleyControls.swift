import WidgetKit
import SwiftUI
import AppIntents

/// Control Center / Lock Screen / Action Button control that logs a single
/// puff without opening Puffley (contract priority: never cut). Fires
/// `LogPuffIntent`, which writes through the app-group store the app reads.
struct LogPuffControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.puffley.Puffley.LogPuffControl") {
            ControlWidgetButton(action: LogPuffIntent()) {
                Label("Log a puff", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Log a puff")
        .description("Log one puff without opening Puffley.")
    }
}

/// Control that starts a craving delay (last-used duration) from Control
/// Center, the Lock Screen, or the Action Button. Fires `ReportCravingIntent`,
/// giving the user space before deciding — non-punitive by construction.
struct StartCravingDelayControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.puffley.Puffley.CravingDelayControl") {
            ControlWidgetButton(action: ReportCravingIntent()) {
                Label("Delay a craving", systemImage: "wind")
            }
        }
        .displayName("Delay a craving")
        .description("Start a short delay to give yourself some space.")
    }
}
