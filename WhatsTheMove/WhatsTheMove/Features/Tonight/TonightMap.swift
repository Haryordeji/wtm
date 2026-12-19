//
//  TonightMap.swift
//  WhatsTheMove
//
//  The top ten picks on a map, numbered in the list's order, with their cards
//  in a row along the bottom. Tapping a pin and swiping the cards select the
//  same pick, so a pin hidden under its neighbors is still a swipe away. Tap a
//  card to open the place.
//

import SwiftUI
import MapKit

struct TonightMap: View {
    let picks: [Pick]
    let requestId: String?
    /// Each pick's rank as served, for logging. After a hide the pins are
    /// renumbered; the ranks aren't.
    let ranks: [String: Int]
    var showsUser: Bool
    var showsWalk = true
    let open: (Pick) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Ten is what a person compares; the rest are a scroll away in the list.
    private var shown: [Pick] { Array(picks.prefix(10)) }

    @State private var selection: String?
    @State private var position: MapCameraPosition = .automatic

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
            if !shown.isEmpty { cards }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: selection)
        .onAppear { selection = firstSelection }
        .onChange(of: selection) { old, new in
            // Tapping the map away from a pin clears MapKit's selection: keep
            // the cards on a pick.
            if new == nil, let old {
                selection = old
            } else if let new, let index = shown.firstIndex(where: { $0.id == new }) {
                EventLogger.shared.impression(venueId: shown[index].venue.id, surface: .map, requestId: requestId, position: ranks[shown[index].venue.id] ?? index)
            }
        }
        // A new area or vibe: frame the new picks and select the first.
        .onChange(of: picks.map(\.id)) {
            selection = picks.first?.id
            position = .automatic
        }
    }

    /// A card per pin, a page each, centered, with its neighbors peeking in
    /// so the row reads as swipeable. Each card keeps its own height, sitting
    /// on the bottom edge, rather than stretching around empty space.
    private var cards: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .bottom, spacing: Space.s) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, pick in
                    Button { open(pick) } label: {
                        // Compact at accessibility sizes, so the cards leave room for the map.
                        PickCard(pick: pick, style: typeSize.isAccessibilitySize ? .compact : .standard, showsWalk: showsWalk, rank: index + 1)
                    }
                    .buttonStyle(.plain)
                    .containerRelativeFrame(.horizontal)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        // Centered both ways: swiping snaps a card between the margins, and a
        // pin tap scrolls its card to the same place.
        .scrollPosition(id: $selection, anchor: .center)
        .contentMargins(.horizontal, Space.xl, for: .scrollContent)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.bottom, Space.s)
    }

    private var firstSelection: String? {
        #if DEBUG
        if let rank = DebugLaunch.mapPick, shown.indices.contains(rank - 1) { return shown[rank - 1].id }
        #endif
        return shown.first?.id
    }
}
