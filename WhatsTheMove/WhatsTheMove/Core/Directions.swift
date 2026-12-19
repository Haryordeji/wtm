//
//  Directions.swift
//  WhatsTheMove
//
//  Apple Maps, from any screen that shows a place: walking directions, or
//  the place itself.
//

import MapKit

extension Venue {
    func openWalkingDirections() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    /// The place on Apple Maps' own map, for a look around before deciding.
    func openInMaps() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.openInMaps()
    }
}
