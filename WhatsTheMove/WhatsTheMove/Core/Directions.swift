//
//  Directions.swift
//  WhatsTheMove
//
//  Apple Maps, from any screen that shows a place: directions, or the place
//  itself.
//

import MapKit

extension Venue {
    /// Walking where it's a walk from where you are, else the way you set
    /// Maps to go: a friend's plan across the river isn't a walk (UX
    /// twelfth pass). Unknown, Maps decides.
    func openDirections(from here: CLLocation?) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        let away = here?.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
        let walk = away.map { $0 <= Self.walkableMeters } ?? false
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: walk ? MKLaunchOptionsDirectionsModeWalking : MKLaunchOptionsDirectionsModeDefault])
    }

    /// Up to what a card calls a 25-minute walk: a straight line times 1.3,
    /// at 80 meters a minute, rounded (`geo.util.ts`).
    static let walkableMeters = 25.5 * 80 / 1.3

    /// The place on Apple Maps' own map, for a look around before deciding.
    func openInMaps() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.openInMaps()
    }
}
