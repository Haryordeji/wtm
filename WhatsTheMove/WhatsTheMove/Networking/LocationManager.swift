//
//  LocationManager.swift
//  WhatsTheMove
//
//  Observable wrapper around CLLocationManager.
//  Requests Always authorization (MVP) and publishes the user's
//  current coordinate so the map can react to it automatically.
//  Also drives the presence heartbeat loop.
//

import Foundation
import CoreLocation
import Observation

@Observable
class LocationManager: NSObject {

    // MARK: - Singleton

    static let shared = LocationManager()

    // MARK: - Published State

    /// The most recent coordinate received from Core Location, or nil before
    /// the first fix arrives (or when permission is denied).
    var userLocation: CLLocationCoordinate2D?

    /// Mirrors CLLocationManager.authorizationStatus so views can react to
    /// permission changes without touching the underlying manager directly.
    var authorizationStatus: CLAuthorizationStatus = .notDetermined

    /// The venue the user is currently checked in at (set by presence heartbeat
    /// responses). Nil when the user isn't within any venue's geofence.
    var currentVenue: CurrentVenue?

    // MARK: - Private

    private let clManager = CLLocationManager()
    private var heartbeatTimer: Timer?
    private var isMonitoringPresence = false

    // MARK: - Init

    private override init() {
        super.init()
        clManager.delegate = self
        clManager.desiredAccuracy = kCLLocationAccuracyBest
        // Capture the current status in case permission was granted in a
        // previous session — this avoids an unnecessary permission prompt.
        authorizationStatus = clManager.authorizationStatus
    }

    // MARK: - Public API

    /// Call this once when the map screen appears.
    /// • If permission is already granted  → starts location updates immediately.
    /// • If status is .notDetermined       → triggers the system prompt.
    /// • If denied/restricted              → authorizationStatus reflects that; UI
    ///   can react and guide the user to Settings if needed.
    func requestPermission() {
        switch clManager.authorizationStatus {
        case .notDetermined:
            // Requesting Always will show the "Allow Once / While Using / Always"
            // sheet.  Requires BOTH plist keys (see README in PR description).
            clManager.requestAlwaysAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            // Already have permission — just make sure updates are running.
            clManager.startUpdatingLocation()
        default:
            // Denied or restricted — nothing to do here; the view layer should
            // surface a prompt to open Settings.
            break
        }
    }

    /// Start the presence heartbeat loop. Called once after the user authenticates.
    /// - Foreground: a 60-second `Timer` sends the heartbeat as long as we have
    ///   a coordinate.
    /// - Background: `startMonitoringSignificantLocationChanges` wakes the app
    ///   on meaningful moves; the delegate callback pipes into the same
    ///   `sendHeartbeat()` path.
    /// If permission hasn't landed yet, the method still flips the monitoring
    /// flag so the delegate's auth-change hook can kick things off when it does.
    @MainActor
    func startPresenceMonitoring() {
        guard !isMonitoringPresence else { return }
        isMonitoringPresence = true

        switch clManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            clManager.startUpdatingLocation()
            clManager.startMonitoringSignificantLocationChanges()
            scheduleHeartbeatTimer()
            Task { await self.sendHeartbeat() }
        default:
            // Permission not yet granted — the delegate will start things up
            // once the user answers the prompt.
            break
        }
    }

    /// Stop the heartbeat loop and clear the cached current venue. Called
    /// during logout so the next user doesn't inherit the old state.
    @MainActor
    func stopPresenceMonitoring() {
        isMonitoringPresence = false
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        clManager.stopMonitoringSignificantLocationChanges()
        currentVenue = nil
    }

    // MARK: - Presence internals

    @MainActor
    private func scheduleHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        // Timer fires on the main run loop; the closure hops into a Task to
        // call the async heartbeat method.
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.sendHeartbeat()
            }
        }
    }

    @MainActor
    private func sendHeartbeat() async {
        guard isMonitoringPresence, let coord = userLocation else { return }
        do {
            let response = try await APIClient.shared.updatePresence(
                latitude: coord.latitude,
                longitude: coord.longitude
            )
            currentVenue = response.currentVenue
        } catch {
            // Non-fatal — server hiccups or transient auth issues shouldn't
            // crash the loop. The next tick will retry.
            print("Presence heartbeat failed: \(error)")
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension LocationManager: CLLocationManagerDelegate {

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus

        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            clManager.startUpdatingLocation()
            // If startPresenceMonitoring() was called before permission landed,
            // pick up where it left off now.
            if isMonitoringPresence {
                clManager.startMonitoringSignificantLocationChanges()
                Task { @MainActor [weak self] in
                    self?.scheduleHeartbeatTimer()
                    await self?.sendHeartbeat()
                }
            }
        case .denied, .restricted:
            // Stop trying; surface this to the UI via authorizationStatus.
            clManager.stopUpdatingLocation()
            clManager.stopMonitoringSignificantLocationChanges()
            heartbeatTimer?.invalidate()
            heartbeatTimer = nil
            userLocation = nil
            currentVenue = nil
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        // Take the freshest fix.
        userLocation = locations.last?.coordinate

        // Significant-change deliveries also land here — fire a heartbeat so
        // the backend sees us move into/out of a geofence even if the app was
        // backgrounded when the foreground timer was paused.
        if isMonitoringPresence {
            Task { @MainActor [weak self] in
                await self?.sendHeartbeat()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        // Non-fatal — log it and carry on.  The user dot simply won't appear.
        print("LocationManager error: \(error.localizedDescription)")
    }
}
