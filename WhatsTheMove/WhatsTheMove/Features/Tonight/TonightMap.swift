//
//  TonightMap.swift
//  WhatsTheMove
//
//  The top ten picks on a map, numbered in the list's order, with their cards
//  in a row along the bottom. Tapping a pin and swiping the cards select the
//  same pick, so a pin hidden under its neighbors is still a swipe away. Tap a
//  card to open the place. Zoomed in, the map follows the cards to pins off
//  screen. A notice (Undo after a hide) floats just above the cards, and the
//  map keeps its pins clear of it.
//

import SwiftUI
import MapKit

struct TonightMap<Notice: View>: View {
    let picks: [Pick]
    let requestId: String?
    /// Each pick's rank as served, for logging. After a hide the pins are
    /// renumbered; the ranks aren't.
    let ranks: [String: Int]
    var showsUser: Bool
    var showsWalk = true
    let open: (Pick) -> Void
    let notice: Notice

    init(picks: [Pick], requestId: String?, ranks: [String: Int], showsUser: Bool, showsWalk: Bool = true, open: @escaping (Pick) -> Void, @ViewBuilder notice: () -> Notice) {
        self.picks = picks
        self.requestId = requestId
        self.ranks = ranks
        self.showsUser = showsUser
        self.showsWalk = showsWalk
        self.open = open
        self.notice = notice()
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Ten is what a person compares; the rest are a scroll away in the list.
    private var shown: [Pick] { Array(picks.prefix(10)) }

    @State private var selection: String?
    @State private var position: MapCameraPosition = .automatic
    /// The camera as it is right now, mid-move included, and the map's size
    /// and covered edges, for following the cards to pins off screen.
    @State private var live = LiveCamera()
    @State private var frame = MapFrame()
    @State private var noticeHeight: CGFloat = 0
    /// A new list was just framed: its first selection mustn't be followed
    /// from the old list's view.
    @State private var reframed = false

    private struct MapFrame: Equatable {
        var size = CGSize.zero
        var insets = EdgeInsets()
    }

    /// Changes every frame while the map moves, so it's kept where changing
    /// it doesn't redraw the view.
    private final class LiveCamera {
        var camera: MapCamera?
    }

    var body: some View {
        MapReader { proxy in
            map(proxy)
        }
    }

    private func map(_ proxy: MapProxy) -> some View {
        Map(position: $position, selection: $selection) {
            if showsUser { UserAnnotation() }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, pick in
                Marker(pick.venue.name, monogram: Text("\(index + 1)"), coordinate: pick.venue.coordinate)
                    .tint(Color.wtmPin)
                    .tag(pick.id)
            }
        }
        .onMapCameraChange(frequency: .continuous) { live.camera = $0.camera }
        .onGeometryChange(for: MapFrame.self) { MapFrame(size: $0.size, insets: $0.safeAreaInsets) } action: { frame = $0 }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            if showsUser { MapUserLocationButton() }
            MapCompass()
        }
        // Framing all pins allows for their normal size; the selected one is
        // bigger, and would tuck under the area and vibe controls.
        .safeAreaPadding(.top, Space.xl)
        // The notice covers the map, not the cards: pins, the Maps logo and
        // following the cards all keep clear of it.
        .safeAreaPadding(.bottom, noticeHeight)
        .safeAreaInset(edge: .bottom) {
            if !shown.isEmpty {
                cards
                    // Over the map rather than pushing the cards up while it shows.
                    .overlay(alignment: .top) {
                        VStack(spacing: 0) { notice }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { noticeHeight = $0 }
                            .alignmentGuide(.top) { $0[.bottom] }
                    }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: selection)
        .onAppear {
            let first = firstSelection
            position = startPosition(showing: first)
            selection = first
            #if DEBUG
            debugZoomAndSwipe()
            #endif
        }
        .onChange(of: selection) { old, new in
            // Tapping the map away from a pin clears MapKit's selection: keep
            // the cards on a pick.
            if new == nil, let old {
                selection = old
            } else if let new, let index = shown.firstIndex(where: { $0.id == new }) {
                EventLogger.shared.impression(venueId: shown[index].venue.id, surface: .map, requestId: requestId, position: ranks[shown[index].venue.id] ?? index)
                if reframed { reframed = false } else { follow(shown[index], proxy: proxy) }
            }
        }
        .onChange(of: picks.map(\.id)) { old, new in
            // One pick hidden: the map stays put, and if it was the selected
            // one, the pick that moves into its place is selected, not #1.
            if new.count == old.count - 1, Set(old).subtracting(new).count == 1, let current = selection {
                if !new.contains(current), let index = old.firstIndex(of: current) {
                    selection = new.indices.contains(index) ? new[index] : new.last
                }
                return
            }
            // One pick back (Undo): the map stays put too, with that pick
            // selected, so its card and pin show where it went back.
            let added = Set(new).subtracting(old)
            if new.count == old.count + 1, added.count == 1, let back = added.first {
                selection = back
                return
            }
            // A new area or vibe: frame the new picks and select the first.
            if selection != new.first { reframed = true }
            position = startPosition(showing: new.first)
            selection = new.first
        }
    }

    /// The first view: the picks within a walk (and the selected one), so
    /// the nearby pins spread out instead of piling up to fit one across the
    /// river. A walk is 20 minutes, or about as far as the third-nearest pick
    /// where fewer are that close (outer neighborhoods), so at least three
    /// show. The far ones are a swipe away, and swiping to one zooms out to
    /// show it (`follow`). All of them when they're all that near, or with no
    /// walk times (browsing an area).
    private func startPosition(showing id: String?) -> MapCameraPosition {
        let walks = shown.compactMap(\.walkMinutes).sorted()
        let reach = walks.count >= 3 ? max(20, walks[2] * 3 / 2) : 20
        let near = shown.filter { $0.id == id || ($0.walkMinutes ?? .max) <= reach }
        guard near.count >= 3, near.count < shown.count, let first = near.first else { return .automatic }
        var box = MKMapRect.null
        for pick in near { box = box.union(MKMapRect(origin: MKMapPoint(pick.venue.coordinate), size: MKMapSize(width: 0, height: 0))) }
        // Room for the pins' balloons and names, and never closer than about
        // a kilometer across, so a tight cluster doesn't open at street level.
        let least = 1000 * MKMapPointsPerMeterAtLatitude(first.venue.coordinate.latitude)
        let dx = max(box.width * 0.15, (least - box.width) / 2), dy = max(box.height * 0.15, (least - box.height) / 2)
        return .rect(box.insetBy(dx: -dx, dy: -dy))
    }

    /// Zoomed in, a swiped-to card's pin can be off screen or under the cards
    /// or controls: move the map, at the same zoom, so the pin sits in the
    /// middle of the open part. When every pin is framed (`.automatic`), it's
    /// in view already. Works from the camera as it is mid-move, so
    /// quick swipes in a row each land on their pin.
    private func follow(_ pick: Pick, proxy: MapProxy) {
        guard position != .automatic, let camera = live.camera, frame.size != .zero else { return }
        let open = CGRect(
            x: frame.insets.leading,
            y: frame.insets.top,
            width: frame.size.width - frame.insets.leading - frame.insets.trailing,
            height: frame.size.height - frame.insets.top - frame.insets.bottom
        )
        // Room for the pin's balloon above its point and its name below, and off the sides.
        let clear = open.inset(by: UIEdgeInsets(top: 56, left: Space.xl, bottom: 28, right: Space.xl))
        let point = proxy.convert(pick.venue.coordinate, to: .local)
        if let point, clear.contains(point) { return }
        // More than about a screen away, a pan at the same zoom would land
        // with nothing familiar in view: zoom out to show the pin and where
        // you were looking.
        if let point, !open.insetBy(dx: -open.width, dy: -open.height).contains(point) {
            let from = MKMapPoint(camera.centerCoordinate), to = MKMapPoint(pick.venue.coordinate)
            let both = MKMapRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                position = .rect(both.insetBy(dx: -both.width * 0.3, dy: -both.height * 0.3))
            }
            return
        }
        guard let middle = proxy.convert(CGPoint(x: open.midX, y: open.midY + 28), from: .local) else { return }
        let pin = pick.venue.coordinate
        let center = CLLocationCoordinate2D(
            latitude: camera.centerCoordinate.latitude + pin.latitude - middle.latitude,
            longitude: camera.centerCoordinate.longitude + pin.longitude - middle.longitude
        )
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
            position = .camera(MapCamera(centerCoordinate: center, distance: camera.distance, heading: camera.heading, pitch: camera.pitch))
        }
    }

    #if DEBUG
    private func debugZoomAndSwipe() {
        guard DebugLaunch.mapZoom, let first = shown.first else { return }
        position = .camera(MapCamera(centerCoordinate: first.venue.coordinate, distance: 600))
        Task {
            try? await Task.sleep(for: .seconds(2))
            if let rank = DebugLaunch.mapPick, shown.indices.contains(rank - 1) { selection = shown[rank - 1].id }
        }
    }
    #endif

    /// A card per pin, a page each, centered, with its neighbors peeking in
    /// so the row reads as swipeable. Every card takes the tallest one's
    /// height, so the row has no gap where a tap reaches nothing.
    private var cards: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s) {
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
        if !DebugLaunch.mapZoom, let rank = DebugLaunch.mapPick, shown.indices.contains(rank - 1) { return shown[rank - 1].id }
        #endif
        return shown.first?.id
    }
}
