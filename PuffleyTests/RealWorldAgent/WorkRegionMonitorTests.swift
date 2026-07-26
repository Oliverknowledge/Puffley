import XCTest
import CoreLocation
@testable import Puffley

/// The saved Work region must persist across launches (it's the user's opt-in
/// anchor) and clear cleanly on removal. The Core Location callbacks themselves are
/// exercised on the simulator; this locks the persistence + load roundtrip.
@MainActor
final class WorkRegionMonitorTests: XCTestCase {

    private func freshDefaults() -> UserDefaults {
        let suite = "test.workregion.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    func testSeededRegionPersistsAndReloads() {
        let defaults = freshDefaults()
        let monitor = WorkRegionMonitor(defaults: defaults)
        XCTAssertFalse(monitor.hasSavedWorkRegion)

        monitor.debugSeedRegion(latitude: 37.7858, longitude: -122.4064, radius: 120, label: "work")
        XCTAssertTrue(monitor.hasSavedWorkRegion)
        XCTAssertEqual(monitor.savedRegion?.label, "work")

        // A fresh monitor over the same defaults must reload the region.
        let reloaded = WorkRegionMonitor(defaults: defaults)
        XCTAssertTrue(reloaded.hasSavedWorkRegion)
        XCTAssertEqual(reloaded.savedRegion?.radius, 120)
        XCTAssertEqual(reloaded.savedRegion?.latitude ?? 0, 37.7858, accuracy: 0.0001)
    }

    func testClearRemovesPersistedRegion() {
        let defaults = freshDefaults()
        let monitor = WorkRegionMonitor(defaults: defaults)
        monitor.debugSeedRegion(latitude: 1, longitude: 2, label: "work")
        monitor.clearSavedRegion()
        XCTAssertFalse(monitor.hasSavedWorkRegion)
        // And it stays gone for a fresh instance.
        XCTAssertFalse(WorkRegionMonitor(defaults: defaults).hasSavedWorkRegion)
    }
}
