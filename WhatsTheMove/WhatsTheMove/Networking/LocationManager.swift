//
//  LocationManager.swift
//  WhatsTheMove
//
//  Observable wrapper around CLLocationManager.
//  Requests Always authorization (MVP) and publishes the user's
//  current coordinate so the map can react to it automatically.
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

    // MARK: - Private

    private let clManager = CLLocationManager()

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
}

// MARK: - CLLocationManagerDelegate

extension LocationManager: CLLocationManagerDelegate {

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus

        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            clManager.startUpdatingLocation()
        case .denied, .restricted:
            // Stop trying; surface this to the UI via authorizationStatus.
            clManager.stopUpdatingLocation()
            userLocation = nil
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        // Take the freshest fix.
        userLocation = locations.last?.coordinate
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        // Non-fatal — log it and carry on.  The user dot simply won't appear.
        print("LocationManager error: \(error.localizedDescription)")
    }
}
