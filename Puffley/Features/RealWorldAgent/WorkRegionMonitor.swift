import Foundation
import CoreLocation

/// The real-world *sensing* organ of the agent loop: turns a Core Location region
/// exit into the on-device `leftSavedWorkRegion` fact. Nothing here leaves the
/// device — the callback carries only the named signal, never coordinates.
///
/// The user must first save and label a Work region (`saveCurrentLocationAsWork`).
/// Exit is detected two ways, both real Core Location: the OS `didExitRegion`
/// callback AND a containment check over `didUpdateLocations` (was-inside →
/// now-outside). The second makes the signal reliable on the Simulator, where
/// `simctl location set` drives real location updates but OS region events are
/// flaky. A single crossing fires the callback once (debounced).
@MainActor
@Observable
public final class WorkRegionMonitor: NSObject, CLLocationManagerDelegate {

    /// A saved, user-labelled region (persisted). Coordinates never leave the device.
    public struct SavedRegion: Codable, Equatable {
        public var latitude: Double
        public var longitude: Double
        public var radius: Double
        public var label: String
    }

    public private(set) var authorizationStatus: CLAuthorizationStatus
    public private(set) var savedRegion: SavedRegion?
    /// Called (on the main actor) when the user leaves the saved Work region.
    public var onLeftWorkRegion: (() -> Void)?

    public var hasSavedWorkRegion: Bool { savedRegion != nil }

    private let manager: CLLocationManager
    private let defaults: UserDefaults
    private let regionID = "puffley.work.region"
    private let storageKey = "puffley.work.region.saved"
    private var lastLocation: CLLocation?
    /// Whether we currently believe the user is inside the region — the edge we
    /// watch for a → outside transition. `nil` until the first fix.
    private var isInsideRegion: Bool?

    public init(defaults: UserDefaults = .standard, manager: CLLocationManager = CLLocationManager()) {
        self.manager = manager
        self.defaults = defaults
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if let data = defaults.data(forKey: storageKey),
           let region = try? JSONDecoder().decode(SavedRegion.self, from: data) {
            savedRegion = region
        }
    }

    /// Ask for location permission (opt-in). Safe to call repeatedly.
    public func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    /// Begin monitoring the saved region, if any and if authorized. Idempotent.
    public func start() {
        #if DEBUG
        print("[AGENTLOOP] start() savedRegion=\(savedRegion != nil) auth=\(authorizationStatus.rawValue) isAuthorized=\(isAuthorized)")
        #endif
        guard savedRegion != nil, isAuthorized else { return }
        manager.startUpdatingLocation()
        if let region = circularRegion { manager.startMonitoring(for: region) }
    }

    public func stop() {
        manager.stopUpdatingLocation()
        if let region = circularRegion { manager.stopMonitoring(for: region) }
    }

    /// Save the device's current location as the labelled Work region and start
    /// monitoring it. Uses the freshest fix; requests one if needed.
    public func saveCurrentLocationAsWork(label: String = "work", radius: Double = 150) {
        guard let loc = lastLocation ?? manager.location else {
            // No fix yet — ask for one; the user can retry the save in a moment.
            manager.requestLocation()
            return
        }
        let region = SavedRegion(latitude: loc.coordinate.latitude,
                                 longitude: loc.coordinate.longitude,
                                 radius: radius, label: label)
        savedRegion = region
        isInsideRegion = true   // we're standing in it as we save it
        if let data = try? JSONEncoder().encode(region) { defaults.set(data, forKey: storageKey) }
        start()
    }

    /// Forget the saved region (used by demo reset / opt-out).
    public func clearSavedRegion() {
        stop()
        savedRegion = nil
        isInsideRegion = nil
        defaults.removeObject(forKey: storageKey)
    }

    /// Whether location is authorized enough for the agent to act on a
    /// location-sourced signal (the policy reads this, never infers it).
    public var isAuthorizedForAgent: Bool { isAuthorized }

    private var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    private var circularRegion: CLCircularRegion? {
        guard let r = savedRegion else { return nil }
        let region = CLCircularRegion(
            center: CLLocationCoordinate2D(latitude: r.latitude, longitude: r.longitude),
            radius: r.radius, identifier: regionID)
        region.notifyOnExit = true
        region.notifyOnEntry = true
        return region
    }

    // MARK: - CLLocationManagerDelegate

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            self.start()
        }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in self.ingest(loc) }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        guard region.identifier == regionID else { return }
        Task { @MainActor in self.fireExit() }
    }

    public nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Location failures are non-fatal: the agent simply stays silent. The
        // craving-support experience never depends on this.
    }

    /// Containment edge detection over real location updates.
    private func ingest(_ loc: CLLocation) {
        lastLocation = loc
        guard let r = savedRegion else { return }
        let center = CLLocation(latitude: r.latitude, longitude: r.longitude)
        let distance = loc.distance(from: center)
        let inside = distance <= r.radius
        #if DEBUG
        print("[AGENTLOOP] ingest distance=\(Int(distance))m inside=\(inside) was=\(String(describing: isInsideRegion)) auth=\(authorizationStatus.rawValue)")
        #endif
        defer { isInsideRegion = inside }
        if isInsideRegion == true && inside == false {
            fireExit()
        }
    }

    #if DEBUG
    /// Seed a saved region at explicit coordinates (demo scaffolding only). This
    /// does NOT bypass anything downstream — it stands in for the user having saved
    /// their Work region, so a `simctl location` change drives a REAL exit through
    /// the same delegate callbacks as production.
    public func debugSeedRegion(latitude: Double, longitude: Double,
                                radius: Double = 150, label: String = "work") {
        let region = SavedRegion(latitude: latitude, longitude: longitude, radius: radius, label: label)
        savedRegion = region
        isInsideRegion = nil
        if let data = try? JSONEncoder().encode(region) { defaults.set(data, forKey: storageKey) }
        start()
    }
    #endif

    /// Emit the exit once, debounced against the OS + containment both firing.
    private var lastExitFiredAt: Date?
    private func fireExit() {
        let now = Date()
        if let last = lastExitFiredAt, now.timeIntervalSince(last) < 2 { return }
        lastExitFiredAt = now
        isInsideRegion = false
        onLeftWorkRegion?()
    }
}
