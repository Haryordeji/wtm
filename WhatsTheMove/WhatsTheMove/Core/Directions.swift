//
//  Directions.swift
//  WhatsTheMove
//
//  Walking directions in Apple Maps, from any screen that shows a place.
//

import MapKit

extension Venue {
    func openWalkingDirections() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}
