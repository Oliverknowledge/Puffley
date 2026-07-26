import WidgetKit
import SwiftUI

/// The widget-extension entry point. Hosts Puffley's Live Activities (craving
/// delay + vaping session) and its Control Center / Lock Screen / Action Button
/// Controls. The domain logic is the app's shared backbone — the same source
/// files, compiled into this target — so a puff logged from a Control lands in
/// the exact store the app reads.
@main
struct PuffleyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        // Live Activities
        CravingDelayLiveActivity()
        VapeSessionLiveActivity()
        // Controls (iOS 18)
        LogPuffControl()
        StartCravingDelayControl()
    }
}
