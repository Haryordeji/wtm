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
    /// twelfth pass). The server's walk where the screen has one, since it
    /// knows the water (D-044): a distance with no walk is across it, where
    /// a straight line under 1.6 km read as a walk. Else that straight line.
    /// Unknown, Maps decides.
    func openDirections(from here: CLLocation?, walkMinutes: Int? = nil, distanceMeters: Int? = nil) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        let walk: Bool
        if distanceMeters != nil {
            walk = (walkMinutes ?? .max) <= 25
        } else {
            let away = here?.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
            walk = away.map { $0 <= Self.walkableMeters } ?? false
        }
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
