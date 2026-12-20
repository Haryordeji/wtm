//
//  TonightMap.swift
//  WhatsTheMove
//
//  The top ten picks on a map, numbered in the list's order, with their cards
//  in a row along the bottom. Tapping a pin and swiping the cards select the
//  same pick, so a pin hidden under its neighbors is still a swipe away. Tap a
//  card to open the place. It opens on the picks within a walk, with "Show
//  all" while pins are out of view, and keeps its view when the same list
//  is refreshed. A pick with no room for its pin is a ring until there is.
//  Zoomed in, the map follows the cards to pins off screen. A
//  notice (Undo after a hide) floats just above the cards, and the map keeps
//  its pins clear of it. For VoiceOver the cards come before the map: they
//  carry the rank and everything else, and the pins only names.
//

import SwiftUI
import MapKit

struct TonightMap<Notice: View>: View {
    let picks: [Pick]
    /// Which list this is (area, vibe): a new one is framed afresh, the same
    /// one refreshed keeps the view.
    let listKey: String
    let requestId: String?
    /// Each pick's rank as served, for logging. After a hide the pins are
    /// renumbered; the ranks aren't.
    let ranks: [String: Int]
    var showsUser: Bool
    var showsWalk = true
    /// Where walk times are measured from (you, or the area's center).
    var anchor: CLLocationCoordinate2D?
    let open: (Pick) -> Void
    let notice: Notice

    init(picks: [Pick], listKey: String, requestId: String?, ranks: [String: Int], showsUser: Bool, showsWalk: Bool = true, anchor: CLLocationCoordinate2D? = nil, open: @escaping (Pick) -> Void, @ViewBuilder notice: () -> Notice) {
        self.picks = picks
        self.listKey = listKey
        self.requestId = requestId
        self.ranks = ranks
        self.showsUser = showsUser
        self.showsWalk = showsWalk
        self.anchor = anchor
        self.open = open
        self.notice = notice()
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Ten is what a person compares; the rest are a scroll away in the list.
    private var shown: [Pick] { Array(picks.prefix(10)) }

    @State private var selection: String?
    @State private var position: MapCameraPosition = .automatic
    /// The camera as it is right now, mid-move included, and the size of the
    /// open map (between the controls and the cards), for framing pins and
    /// following the cards to pins off screen.
    @State private var live = LiveCamera()
    @State private var mapSize = CGSize.zero
    @State private var noticeHeight: CGFloat = 0
    /// A new list was just framed: its first selection mustn't be followed
    /// from the old list's view.
    @State private var reframed = false
    /// Pins out of view, which "Show all" brings in.
    @State private var leftOut = 0
    /// "Show all"'s size, measured, for the room kept clear under it.
    @State private var showAllSize = CGSize(width: 180, height: 52)
    /// The list the view was framed for, and the pick just hidden (so only
    /// that pick coming back reads as Undo).
    @State private var framedKey: String?
    @State private var hiddenId: String?
    /// Picks with no room for their pin, shown as dots, and picks out of
    /// view, left off (`declutter`). Their cards still have them all.
    @State private var asDots: Set<String> = []
    /// Discs moved aside, in points, so nothing covers them and none sits
    /// on a pin's point or another disc (`declutter`).
    @State private var shifts: [String: CGSize] = [:]
    @State private var offMap: Set<String> = []
    /// Whether the selected pin's name has room under it.
    @State private var nameFits = false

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
            ForEach(Array(shown.enumerated()).filter { !offMap.contains($0.element.id) }, id: \.element.id) { index, pick in
                if asDots.contains(pick.id) {
                    // The title stays, hidden: VoiceOver hears it among the
                    // map's labels, as it does a pin's name, and an empty one
                    // reads "Map pin" there instead.
                    // A moved disc is placed by its anchor, so its tap area
                    // stays its own and doesn't reach over the pins beside it.
                    let shift = shifts[pick.id] ?? .zero
                    let anchor = UnitPoint(x: 0.5 - shift.width / CrowdedPin.size, y: 0.5 - shift.height / CrowdedPin.size)
                    Annotation(pick.venue.name, coordinate: pick.venue.coordinate, anchor: anchor) {
                        CrowdedPin(number: index + 1, label: "\(index + 1), \(pick.venue.name)") { selection = pick.id }
                    }
                    .annotationTitles(.hidden)
                } else {
                    Marker(pick.venue.name, monogram: Text("\(index + 1)"), coordinate: pick.venue.coordinate)
                        // Names only on the selected pin, where nothing covers
                        // it: MapKit drops some names where pins crowd, so one
                        // could sit beside the wrong number. Its card names it too.
                        .annotationTitles(pick.id == selection && nameFits ? .automatic : .hidden)
                        .tint(Color.wtmPin)
                        .tag(pick.id)
                }
            }
        }
        .onMapCameraChange(frequency: .continuous) { live.camera = $0.camera }
        .onMapCameraChange(frequency: .onEnd) { _ in
            countOutOfView(proxy)
            declutter(selected: selection) { proxy.convert($0, to: .local) }
        }
        // The open map: the size excludes what the controls and cards cover,
        // and the map's own coordinates start at its top left.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0 }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            if showsUser { MapUserLocationButton() }
            MapCompass()
        }
        .overlay(alignment: .top) { showAll }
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
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                holdContent(height - noticeHeight, proxy)
                                noticeHeight = height
                            }
                            .alignmentGuide(.top) { $0[.bottom] }
                    }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: selection)
        .accessibilityElement(children: .contain)
        .onAppear {
            // Once: coming back from a place (or after hiding one there)
            // keeps the map where it was, on the same card.
            guard selection == nil else { return }
            let first = firstSelection
            framedKey = listKey
            frameStart(showing: first)
            // Framed already: the first selection mustn't be followed.
            if first != nil { reframed = true }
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
                declutter(selected: new) { proxy.convert($0, to: .local) }
                EventLogger.shared.impression(venueId: shown[index].venue.id, surface: .map, requestId: requestId, position: ranks[shown[index].venue.id] ?? index)
                if reframed { reframed = false } else { follow(shown[index], proxy: proxy) }
            }
        }
        .onChange(of: picks.map(\.id)) { old, new in
            let removed = Set(old).subtracting(new), added = Set(new).subtracting(old)
            // One pick hidden: the map stays put, and if it was the selected
            // one, the pick that moves into its place is selected, not #1.
            if new.count == old.count - 1, removed.count == 1, added.isEmpty {
                hiddenId = removed.first
                // Hold the view as it is: Undo's bar pads the map's bottom, and
                // MapKit would refit a framed rect into what's left.
                if let camera = live.camera { position = .camera(camera) }
                countOutOfView(proxy)
                declutter(selected: selection) { proxy.convert($0, to: .local) }
                if let current = selection, !new.contains(current), let index = old.firstIndex(of: current) {
                    let next = new.indices.contains(index) ? new[index] : new.last
                    // Once the hold has landed, so following the new pick
                    // reads the map as it is.
                    Task { selection = next }
                }
                return
            }
            // That pick back (Undo): the map stays put too, with it selected,
            // so its card and pin show where it went back.
            if new.count == old.count + 1, removed.isEmpty, let back = added.first, added.count == 1, back == hiddenId {
                hiddenId = nil
                selection = back
                countOutOfView(proxy)
                declutter(selected: selection) { proxy.convert($0, to: .local) }
                return
            }
            hiddenId = nil
            // The same list refreshed: the map stays put, on the same pick.
            if listKey == framedKey, let current = selection, new.prefix(10).contains(current) {
                countOutOfView(proxy)
                declutter(selected: current) { proxy.convert($0, to: .local) }
                return
            }
            // A new area or vibe: frame the new picks and select the first.
            framedKey = listKey
            if selection != new.first { reframed = true }
            frameStart(showing: new.first)
            selection = new.first
        }
    }

    /// The first view: the picks within a walk, the selected one and where
    /// you are (or the area's center), so the nearby pins spread out instead
    /// of piling up to fit one across the river. A walk is 20 minutes, or
    /// about as far as the third-nearest pick where fewer are that close
    /// (outer neighborhoods), so at least three show. "Show all" brings in
    /// the rest, and swiping to one zooms out to show it (`follow`). All of
    /// them when they're all that near. Browsing an area measures from its
    /// center, so its own picks get the room, not the ones beyond it.
    private func frameStart(showing id: String?) {
        let walks = shown.compactMap(\.walkMinutes).sorted()
        let reach = walks.count >= 3 ? max(20, walks[2] * 3 / 2) : 20
        let near = shown.filter { $0.id == id || ($0.walkMinutes ?? .max) <= reach }
        // Only where "Show all", the selected pick's big balloon and the
        // picks' own room all fit: a shorter map (any iPhone SE, or a bar
        // and large text) shows them all, so nothing covers the selected
        // pin (QA twelfth pass: 145 points tall on an SE with a bar).
        let roomy = mapSize.height == 0 || mapSize.height - PinRoom.bottom - PinRoom.top - PinRoom.selectedBalloon >= PinRoom.spread
        guard roomy, near.count >= 3, near.count < shown.count else {
            frameAll(selected: id)
            return
        }
        var points = near.map { (point: MKMapPoint($0.venue.coordinate), rise: $0.id == id ? PinRoom.selectedBalloon : PinRoom.balloon) }
        if let anchor { points.append((MKMapPoint(anchor), PinRoom.dot)) }
        place(framing(points, least: leastWidth, top: PinRoom.top), leftOut: shown.count - near.count, selected: id)
    }

    /// Every pick, the selected one with room for its big balloon and the
    /// rest for theirs. Swiping to a pick near the top then moves the map a
    /// little (`follow`): room for the big balloon over every pick kept the
    /// map still, but opened it several times wider than the picks (UX
    /// eleventh pass). Not MapKit's own framing: that fits what's on the
    /// map, and picks out of view are left off it.
    private func frameAll(selected id: String?) {
        var points = shown.map { (point: MKMapPoint($0.venue.coordinate), rise: $0.id == id ? PinRoom.selectedBalloon : PinRoom.balloon) }
        if let anchor { points.append((MKMapPoint(anchor), PinRoom.dot)) }
        place(framing(points, least: leastWidth, top: showsUser ? PinRoom.top : PinRoom.bare), leftOut: 0, selected: id)
    }

    /// Never closer than about a kilometer across, so a tight cluster
    /// doesn't open at street level.
    private var leastWidth: Double {
        1000 * MKMapPointsPerMeterAtLatitude(shown.first?.venue.coordinate.latitude ?? 40.7)
    }

    private func place(_ rect: MKMapRect, leftOut: Int, selected id: String?) {
        position = .rect(rect)
        self.leftOut = leftOut
        // Where the pins will land, so none shows only to vanish once the map settles.
        if mapSize.width > 0 {
            let scale = rect.width / mapSize.width
            declutter(selected: id) { coordinate in
                let point = MKMapPoint(coordinate)
                return CGPoint(x: (point.x - rect.minX) / scale, y: (point.y - rect.minY) / scale)
            }
        }
    }

    /// Which picks get a pin. The selected one always does, at its size, and
    /// MapKit draws it on top; then rank decides: a pick whose balloon would
    /// sit on a kept one, on where you are, or under "Show all" or the
    /// location button, is a ring until a zoom gives it room, and one out of
    /// view (under the cards, say) is left off. A ring a balloon would hide,
    /// or one on a pin's point, where it reads as part of that pin, moves
    /// just clear of it, so every pick in view shows. Swiping can turn a
    /// neighbor the big balloon covers into a ring beside it.
    private func declutter(selected: String?, point: (CLLocationCoordinate2D) -> CGPoint?) {
        let open = CGRect(origin: .zero, size: mapSize)
        guard !open.isEmpty else { return }
        // "Show all", centered at the top, the location button at the right,
        // the Maps logo and legal link at the bottom left, and the dot for
        // where you are.
        var edges: [CGRect] = [CGRect(x: 0, y: open.maxY - PinRoom.logo.height, width: PinRoom.logo.width, height: PinRoom.logo.height)]
        if leftOut > 0 { edges.append(CGRect(x: open.midX - showAllSize.width / 2, y: 0, width: showAllSize.width, height: Space.s + showAllSize.height)) }
        if showsUser { edges.append(CGRect(x: open.maxX - 66, y: 0, width: 66, height: 72)) }
        var obstacles = edges
        if showsUser, let anchor, let you = point(anchor) {
            obstacles.append(CGRect(x: you.x - PinRoom.you / 2, y: you.y - PinRoom.you / 2, width: PinRoom.you, height: PinRoom.you))
        }
        var kept: [(id: String, point: CGPoint, rect: CGRect)] = []
        var crowded: [(id: String, point: CGPoint)] = []
        var off = Set<String>()
        // The selected pin first: MapKit draws its big balloon over the
        // others, so a better pick under it is a ring like any other (QA
        // tenth pass).
        for pick in shown.filter({ $0.id == selected }) + shown.filter({ $0.id != selected }) {
            let isSelected = pick.id == selected
            guard let p = point(pick.venue.coordinate), open.contains(p) else {
                if !isSelected { off.insert(pick.id) }
                continue
            }
            let rise = isSelected ? PinRoom.selectedBalloon : PinRoom.balloon
            let width = isSelected ? PinRoom.selectedWidth : PinRoom.balloonWidth
            let footprint = CGRect(x: p.x - width / 2, y: p.y - rise, width: width, height: rise)
            // A few points of overlap read as neighbors, not as hidden.
            let onAnother = kept.contains { $0.rect.insetBy(dx: 3, dy: 3).intersects(footprint.insetBy(dx: 3, dy: 3)) }
            let blocked = obstacles.contains { $0.intersects(footprint) }
            // The selected pin stays even under a control: it's drawn anyway,
            // and left out, the picks under it would keep their pins.
            if isSelected || (!onAnother && !blocked) {
                kept.append((pick.id, p, footprint))
            } else {
                crowded.append((pick.id, p))
            }
        }
        // Discs as drawn, best pick first: at their place, or moved just
        // clear of whatever would cover them or read as their own (a balloon
        // or a pin's point, a disc already drawn, a control, the Maps logo,
        // your location), the shortest way out first. Up or down only off
        // the controls and the logo at the map's edges; anywhere else
        // sideways, since below a pin's point a disc reads as part of it.
        // Tested against all of them, so no two share a spot and none sits
        // under a control (UX twelfth pass).
        let r = PinRoom.ring / 2, gap = 2.0
        var blocks: [(rect: CGRect, sideways: Bool)] = obstacles.map { o in (o, !edges.contains(o)) }
        for pin in kept {
            blocks.append((pin.rect, true))
            let c = PinRoom.clear
            blocks.append((CGRect(x: pin.point.x - c, y: pin.point.y - c, width: 2 * c, height: 2 * c), true))
        }
        var moved: [String: CGSize] = [:], drawn: [CGRect] = []
        for pick in crowded {
            let home = CGRect(x: pick.point.x - r, y: pick.point.y - r, width: 2 * r, height: 2 * r)
            var ways: [CGSize] = [.zero], tried: [CGSize] = [], found: CGSize?
            while found == nil, tried.count < 16, let way = ways.min(by: { hypot($0.width, $0.height) < hypot($1.width, $1.height) }) {
                ways.removeAll { $0 == way }
                tried.append(way)
                let at = home.offsetBy(dx: way.width, dy: way.height)
                guard let hit = blocks.first(where: { $0.rect.intersects(at) }) else {
                    if open.contains(at) { found = way }
                    continue
                }
                var next = [CGSize(width: hit.rect.minX - gap - r - pick.point.x, height: way.height),
                            CGSize(width: hit.rect.maxX + gap + r - pick.point.x, height: way.height)]
                if !hit.sideways {
                    next += [CGSize(width: way.width, height: hit.rect.minY - gap - r - pick.point.y),
                             CGSize(width: way.width, height: hit.rect.maxY + gap + r - pick.point.y)]
                }
                ways += next.filter { !tried.contains($0) && !ways.contains($0) }
            }
            // With no way out, it stays at its place.
            let placed = home.offsetBy(dx: found?.width ?? 0, dy: found?.height ?? 0)
            if let found, found != .zero { moved[pick.id] = found }
            blocks.append((placed, true))
            drawn.append(placed)
        }
        // The selected pin's name hangs under its point: shown where it fits
        // on the map and nothing covers it, not cut short (UX eleventh pass).
        var fits = false
        if let pin = kept.first(where: { $0.id == selected }), let name = shown.first(where: { $0.id == selected })?.venue.name {
            let font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12, weight: .semibold))
            let width = (name as NSString).size(withAttributes: [.font: font]).width + 8
            let box = CGRect(x: pin.point.x - width / 2, y: pin.point.y + 2, width: width, height: font.lineHeight + 4)
            let covers = kept.filter { $0.id != selected }.map(\.rect) + drawn + obstacles
            fits = open.contains(box) && !covers.contains { $0.intersects(box) }
        }
        if Set(crowded.map(\.id)) != asDots { asDots = Set(crowded.map(\.id)) }
        if moved != shifts { shifts = moved }
        if off != offMap { offMap = off }
        if fits != nameFits { nameFits = fits }
    }

    /// Undo's bar pads the map's bottom as it comes and goes, which keeps the
    /// Maps logo and legal link clear of it. MapKit then refits a framed rect
    /// into what's left, or keeps a camera centered in it: move the position
    /// with the bar so the map stays where it was. A tick later, once MapKit
    /// has taken the new padding, or it puts the old position back.
    private func holdContent(_ delta: CGFloat, _ proxy: MapProxy) {
        guard delta != 0, mapSize.width > 0 else { return }
        var next: MapCameraPosition?
        if let rect = position.rect {
            // Our rects fill the open map: the same scale over less height.
            let scale = rect.width / mapSize.width
            next = .rect(MKMapRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(1, rect.height - Double(delta) * scale)))
        } else if let camera = position.camera ?? live.camera,
                  let a = proxy.convert(CGPoint(x: 0, y: 0), from: .local),
                  let b = proxy.convert(CGPoint(x: 0, y: 100), from: .local) {
            // One point down the screen, in map points: on a turned map
            // that isn't due south.
            let down = (x: (MKMapPoint(b).x - MKMapPoint(a).x) / 100, y: (MKMapPoint(b).y - MKMapPoint(a).y) / 100)
            var center = MKMapPoint(camera.centerCoordinate)
            center.x -= Double(delta) / 2 * down.x
            center.y -= Double(delta) / 2 * down.y
            next = .camera(MapCamera(centerCoordinate: center.coordinate, distance: camera.distance, heading: camera.heading, pitch: camera.pitch))
        }
        if let next { Task { position = next } }
    }

    /// How many pins are out of the open map, for "Show all": counted when
    /// the map settles, so zooming in brings it back and showing them all
    /// takes it away.
    private func countOutOfView(_ proxy: MapProxy) {
        guard mapSize != .zero else { return }
        let open = CGRect(origin: .zero, size: mapSize)
        leftOut = shown.filter { pick in
            guard let point = proxy.convert(pick.venue.coordinate, to: .local) else { return true }
            return !open.contains(point)
        }.count
    }

    /// The part of the map to show so every point's balloon fits in the open
    /// map below the top's controls, whatever the zoom, and never closer
    /// than `least` (map points) across. MapKit fits a `.rect` to the open
    /// map: the rect returned is all of it at the chosen scale, so it lands
    /// as computed.
    /// The room kept at the top: "Show all" and the location button need
    /// it, and without them the picks get it, which matters when a bar over
    /// the map leaves it short.
    private var topRoom: Double { leftOut > 0 || showsUser ? PinRoom.top : PinRoom.bare }

    private func framing(_ points: [(point: MKMapPoint, rise: Double)], least: Double, top: Double) -> MKMapRect {
        let box = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1.point, size: MKMapSize(width: 0, height: 0))) }
        let width = mapSize.width, height = mapSize.height
        guard width > 0, height > 0 else {
            // Before the map has a size: a share of the box.
            let dx = max(box.width * 0.2, (least - box.width) / 2), dy = max(box.height * 0.2, (least - box.height) / 2)
            return box.insetBy(dx: -dx, dy: -dy)
        }
        // A map too short to keep the picks `PinRoom.spread` up and down (a
        // small phone, a bar over it, large text) gives up room in turn: the
        // selected pick's big balloon first (it may reach under the
        // controls), then the controls' (pins there turn into discs). It
        // framed ten picks a kilometer apart 4 km across on an iPhone SE
        // with a bar (QA twelfth pass).
        var top = top, points = points
        let spread = { height - PinRoom.bottom - top - (points.map(\.rise).max() ?? 0) }
        if spread() < PinRoom.spread { points = points.map { ($0.point, min($0.rise, PinRoom.balloon)) } }
        if spread() < PinRoom.spread { top = PinRoom.bare }
        // Map points per screen point: the box fits across between the
        // sides' room, and each point between its own room above and the
        // bottom's, never under 40 points, or all the map has above the
        // bottom's room where that's less (65 points tall in all on an SE at
        // large accessibility sizes with a bar: one pick landed above it).
        let leastRoom = min(40, max(1, height - PinRoom.bottom))
        var scale = max(box.width / max(40, width - 2 * PinRoom.side), least / width)
        for p in points {
            scale = max(scale, (box.maxY - p.point.y) / max(leastRoom, height - PinRoom.bottom - top - p.rise))
        }
        guard scale > 0 else { return box }
        // Centered across, and in the middle of the room left up and down;
        // where there isn't room for it all, every pick stays above the
        // cards, so "Show all" never shows after showing all.
        let lowestTop = box.maxY - (height - PinRoom.bottom) * scale
        let highestTop = points.map { $0.point.y - (top + $0.rise) * scale }.min() ?? box.minY
        let y = lowestTop <= highestTop ? (lowestTop + highestTop) / 2 : lowestTop
        return MKMapRect(x: box.midX - width * scale / 2, y: y, width: width * scale, height: height * scale)
    }

    /// Shown while pins are out of view, so a gap in the numbers doesn't
    /// read as missing picks.
    @ViewBuilder
    private var showAll: some View {
        if leftOut > 0 {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { frameAll(selected: selection) }
            } label: {
                Label("Show all \(shown.count)", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: .capsule)
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { showAllSize = $0 }
            .accessibilityHint(leftOut == 1 ? "Zooms out to the one out of view" : "Zooms out to the \(leftOut) out of view")
            .padding(.top, Space.s)
            // Over a map, text stops growing where the map's other text does (D-033).
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .transition(.opacity)
        }
    }

    /// A swiped-to card's pin can be off screen or under the cards or
    /// controls: move the map, at the same zoom, so the pin sits in the
    /// middle of the open part, or zoom out when that would be a long way.
    /// When every pin is framed, it's in view already. Works
    /// from the camera as it is mid-move, so quick swipes in a row each land
    /// on their pin.
    private func follow(_ pick: Pick, proxy: MapProxy) {
        guard let camera = live.camera, mapSize != .zero else { return }
        let open = CGRect(origin: .zero, size: mapSize)
        // Room for the pin's balloon above its point, clear of the top's
        // controls, and off the sides and the cards. On a short map, the
        // balloon may reach under the controls.
        let top = min(topRoom + PinRoom.selectedBalloon, max(0, open.height - PinRoom.bottom - 40))
        let clear = open.inset(by: UIEdgeInsets(top: top, left: PinRoom.side, bottom: PinRoom.bottom, right: PinRoom.side))
        // Not yet placed (the map is mid-change): don't guess.
        guard let point = proxy.convert(pick.venue.coordinate, to: .local) else { return }
        if clear.contains(point) { return }
        // A pan of more than half the map would leave little of the old view
        // (from the first view, the next pick across the canal, say): zoom out
        // to show the pin and where you were looking instead.
        if abs(point.x - clear.midX) > open.width / 2 || abs(point.y - clear.midY) > open.height / 2 {
            let from = MKMapPoint(camera.centerCoordinate), to = MKMapPoint(pick.venue.coordinate)
            // Out, never in: at least as wide as the view now.
            var now = 0.0
            if let left = proxy.convert(CGPoint(x: 0, y: open.midY), from: .local),
               let right = proxy.convert(CGPoint(x: open.maxX, y: open.midY), from: .local) {
                // Across the screen, which on a turned map isn't west to east.
                let l = MKMapPoint(left), r = MKMapPoint(right)
                now = hypot(r.x - l.x, r.y - l.y)
            }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                position = .rect(framing([(from, 0), (to, PinRoom.selectedBalloon)], least: now, top: topRoom))
            }
            return
        }
        guard let middle = proxy.convert(CGPoint(x: clear.midX, y: clear.midY), from: .local) else { return }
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
        if DebugLaunch.showAll {
            Task {
                try? await Task.sleep(for: .seconds(3))
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { frameAll(selected: selection) }
            }
        }
        guard DebugLaunch.mapZoom || DebugLaunch.mapSwipe, let first = shown.first else { return }
        if DebugLaunch.mapZoom { position = .camera(MapCamera(centerCoordinate: first.venue.coordinate, distance: 600)) }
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
                    .accessibilityInputLabels([pick.venue.name])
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
        .accessibilitySortPriority(1)
    }

    private var firstSelection: String? {
        #if DEBUG
        if !DebugLaunch.mapZoom, !DebugLaunch.mapSwipe, let rank = DebugLaunch.mapPick, shown.indices.contains(rank - 1) { return shown[rank - 1].id }
        #endif
        return shown.first?.id
    }
}

/// A pick with no room for its pin: a ring where it is (or just beside a
/// balloon that would hide it), so the map still shows every pick in view.
/// Tapping it selects it, which gives it its pin.
private struct CrowdedPin: View {
    /// Its tap area, square, around the disc.
    static let size = 30.0
    let number: Int
    let label: String
    let select: () -> Void

    var body: some View {
        // Numbered, so every pick on the map matches its card (design rules:
        // map pins are numbered). A fixed size, like a pin's number: the disc
        // doesn't grow, and VoiceOver reads the label.
        Text("\(number)")
            .font(.system(size: 11, weight: .bold).monospacedDigit())
            .foregroundStyle(Color.wtmPin)
            .frame(width: PinRoom.ring, height: PinRoom.ring)
            .background(Circle().fill(.white))
            .overlay(Circle().strokeBorder(Color.wtmPin, lineWidth: 2))
            // Room to tap without covering the better pick beside it.
            .frame(width: Self.size, height: Self.size)
            // No line back to its place when moved: tried, several crossed
            // each other and other discs (r32). The number ties it to its
            // card, and selected, its pin stands on the spot.
            .contentShape(.circle)
            .onTapGesture(perform: select)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { select() }
    }
}

/// Room around a point on the map, in points. A pin's balloon rises about
/// 36 above its point and is about 30 wide, the selected one's about 90 and
/// 68 (81 and 67 measured, 2026-12-19), so 36 at the sides keeps it on the
/// map; a crowded pick's disc is 20 across, and one less than 6 from a
/// pin's point reads as part of it. Your location's dot is about 12, and a pin over the 28
/// around it would hide it. The top 76 hold "Show all" and the location
/// button (its bottom is about 68 down); with neither, 8 will do. The Maps
/// logo and legal link take about 108 by 36 at the bottom left, and the
/// bottom 28 keep the lowest pins off their row. Only the selected pin's
/// name shows, where it fits, so framing keeps no room for names. The picks
/// keep at least 60 up and down before any of the rest (`framing`): at
/// 80, an iPhone 17 Pro at the largest text with a bar over the map (264
/// tall) gave up the selected balloon's room, and the balloon reached under
/// "Show all". A map too short for "Show all" and the selected balloon
/// together (under 254: any iPhone SE) frames every pick (`frameStart`).
/// Measured in the simulator, default text size.
private enum PinRoom {
    static let top = 76.0, side = 36.0, bottom = 28.0, bare = 8.0
    static let logo = CGSize(width: 108, height: 36)
    static let balloon = 36.0, selectedBalloon = 90.0, dot = 12.0
    static let balloonWidth = 32.0, selectedWidth = 68.0
    static let ring = 20.0, clear = 6.0, you = 28.0
    static let spread = 60.0
}
