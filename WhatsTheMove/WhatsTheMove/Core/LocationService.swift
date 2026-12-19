//
//  LocationService.swift
//  WhatsTheMove
//
//  When In Use location only, one fix at a time, at about 100 m accuracy: enough
//  to rank places near you. Coordinates go to the server with a request and are
//  never stored there (DECISIONS D-012). There is no background tracking.
//

import CoreLocation
import Observation
import UIKit

@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    enum Access: Equatable {
        case notDetermined
        case denied      // the user said no, or turned it off in Settings
        case restricted  // parental controls or a device policy
        case allowed
    }

    private(set) var access: Access = .notDetermined
    /// The user granted approximate location only (a few km).
    private(set) var isApproximate = false
    private(set) var lastFix: CLLocation?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var waiting: [CheckedContinuation<CLLocation?, Never>] = []
    @ObservationIgnored private var permissionWaiters: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        update(from: manager)
    }

    /// Shows the system prompt (only when not yet asked) and waits for the answer.
    func requestAccess() async {
        guard access == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            permissionWaiters.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    /// A fix no older than `maxAge` seconds, or nil without permission or on failure.
    func currentLocation(maxAge: TimeInterval = 180) async -> CLLocation? {
        guard access == .allowed else { return nil }
        if let lastFix, -lastFix.timestamp.timeIntervalSinceNow < maxAge { return lastFix }
        let fix = await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 {
                manager.requestLocation()
                // Don't hang a screen on a slow GPS: give up after 8 s.
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(8))
                    self?.finish(with: nil)
                }
            }
        }
        // A stale fix beats none when a fresh one fails.
        return fix ?? lastFix
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - Internals

    private func finish(with location: CLLocation?) {
        if let location { lastFix = location }
        let continuations = waiting
        waiting.removeAll()
        continuations.forEach { $0.resume(returning: location) }
    }

    private func update(from manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined: access = .notDetermined
        case .restricted: access = .restricted
        case .denied: access = .denied
        case .authorizedAlways, .authorizedWhenInUse: access = .allowed
        @unknown default: access = .denied
        }
        isApproximate = access == .allowed && manager.accuracyAuthorization == .reducedAccuracy
        if access != .notDetermined {
            let continuations = permissionWaiters
            permissionWaiters.removeAll()
            continuations.forEach { $0.resume() }
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { update(from: manager) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        MainActor.assumeIsolated { finish(with: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(with: nil) }
    }
}
