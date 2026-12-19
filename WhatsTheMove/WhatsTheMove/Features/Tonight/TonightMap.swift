//
//  TonightMap.swift
//  WhatsTheMove
//
//  The top ten picks on a map, numbered in the list's order. Tap a pin to see
//  the pick, with its number, reasons and friends; tap the card to open it.
//

import SwiftUI
import MapKit

struct TonightMap: View {
    let picks: [Pick]
    let requestId: String?
    var showsUser: Bool
    var showsWalk = true
    let open: (Pick) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Ten is what a person compares; the rest are a scroll away in the list.
    private var shown: ArraySlice<Pick> { picks.prefix(10) }

    @State private var selection: String?
    @State private var position: MapCameraPosition = .automatic

    private var selected: Pick? { picks.first { $0.id == selection } }

    var body: some View {
        Map(position: $position, selection: $selection) {
            if showsUser { UserAnnotation() }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, pick in
                Marker(pick.venue.name, monogram: Text("\(index + 1)"), coordinate: pick.venue.coordinate)
                    .tint(Color.wtmPin)
                    .tag(pick.id)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            if showsUser { MapUserLocationButton() }
            MapCompass()
        }
        .safeAreaInset(edge: .bottom) {
            if let selected, let index = picks.firstIndex(of: selected) {
                // Compact at accessibility sizes, so the card leaves room for the map.
                Button { open(selected) } label: {
                    PickCard(pick: selected, style: typeSize.isAccessibilitySize ? .compact : .standard, showsWalk: showsWalk, rank: index + 1)
                }
                .buttonStyle(.plain)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.s)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear {
                    EventLogger.shared.impression(venueId: selected.venue.id, surface: .map, requestId: requestId, position: index)
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: selection)
        .onAppear { selection = picks.first?.id }
        // A new area or vibe: frame the new picks and select the first.
        .onChange(of: picks.map(\.id)) {
            selection = picks.first?.id
            position = .automatic
        }
    }
}
