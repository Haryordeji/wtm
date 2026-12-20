//
//  TonightMap.swift
//  WhatsTheMove
//
//  The top ten picks on a map, numbered in the list's order, with their cards
//  in a row along the bottom. Tapping a pin and swiping the cards select the
//  same pick, so a pin hidden under its neighbors is still a swipe away. Tap a
//  card to open the place. It opens on the picks within a walk, and while
//  pins are out of view the area row above offers "Show all" (`outOfView`).
//  It keeps its view when the same list is refreshed. A pick with no room for its pin is a ring until there is.
//  Zoomed in, the map follows the cards to pins off screen. A
//  notice (Undo after a hide, where no bar is on top) floats just above the
//  cards, and the map keeps the selected pin clear of it. For VoiceOver the cards come before the map: they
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
    /// How many picks are out of view, for the area row's "Show all": off
    /// the map it takes none of its height and covers no pin (UX
    /// seventeenth pass). 0 where it can't show them (a sliver of map).
    @Binding var outOfView: Int
    /// Whether the map is a sliver (`isSliver`), where the area row offers
    /// the list instead (B-52).
    @Binding var sliver: Bool
    /// Goes up each time "Show all" is tapped: every pick framed.
    var showAllRequest = 0
    let open: (Pick) -> Void
    let notice: Notice

    init(picks: [Pick], listKey: String, requestId: String?, ranks: [String: Int], showsUser: Bool, showsWalk: Bool = true, anchor: CLLocationCoordinate2D? = nil, outOfView: Binding<Int> = .constant(0), sliver: Binding<Bool> = .constant(false), showAllRequest: Int = 0, open: @escaping (Pick) -> Void, @ViewBuilder notice: () -> Notice) {
        self.picks = picks
        self.listKey = listKey
        self.requestId = requestId
        self.ranks = ranks
        self.showsUser = showsUser
        self.showsWalk = showsWalk
        self.anchor = anchor
        self._outOfView = outOfView
        self._sliver = sliver
        self.showAllRequest = showAllRequest
        self.open = open
        self.notice = notice()
    }

    @Environment(LocationService.self) private var location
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
    /// How much of it pads the map: all of it where the map stays roomy with
    /// it, none on a shorter one, where it floats over the map instead.
    @State private var noticePad: CGFloat = 0
    /// The picks the view was last framed for, and whether that was before
    /// the map had a size.
    @State private var framedIds: [String] = []
    @State private var framedBlind = false
    /// The bar over the cards changed the map's height: follow the selected
    /// pick again once the map has settled (`follow`).
    @State private var refollow = false
    /// The view is still the first framing: nobody has moved the map,
    /// swiped, or opened a place since (`frameStart`).
    @State private var untouched = false
    /// A new list was just framed: its first selection mustn't be followed
    /// from the old list's view.
    @State private var reframed = false
    /// Pins out of view, which "Show all" brings in.
    @State private var leftOut = 0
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
        .onMapCameraChange(frequency: .onEnd) { context in
            // A framed view is held as the camera it landed on, once it has:
            // MapKit refits a rect whenever the map's height changes, which
            // widened a view you'd moved by 17 to 36% when a bar loaded late
            // (QA seventeenth pass). Only once landed: an end event can come
            // just after a new rect is set (the move a bar's room set off,
            // say), still showing the old view, and holding that undid a late
            // bar's framing (QA and UX eighteenth passes).
            if let target = position.rect, landed(context.rect, on: target) { position = .camera(context.camera) }
            countOutOfView(proxy)
            declutter(selected: selection) { proxy.convert($0, to: .local) }
            // After Undo's bar came: the pick selected after a hide
            // was followed before the map lost the bar's height, and could
            // end up on the Maps logo (UX thirteenth pass).
            if refollow, let id = selection, let pick = shown.first(where: { $0.id == id }) {
                refollow = false
                // Only where its balloon no longer shows whole. Moving it
                // into the room the framing keeps took your dot and most
                // picks under a bar that had just landed, with the balloon
                // still whole 15 points below it (QA nineteenth and twentieth
                // passes), and on a sliver it took all but two picks away.
                let open = CGRect(origin: .zero, size: mapSize)
                if let point = proxy.convert(pick.venue.coordinate, to: .local), shows(balloonAt: point, in: open) {
                    // Stays.
                } else {
                    follow(pick, proxy: proxy)
                }
            }
        }
        // The open map: the size excludes what the controls and cards cover,
        // and the map's own coordinates start at its top left.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { old, new in
            mapSize = new
            // The first view was framed before the map had a size, with a
            // guess at its shape: frame it again now (UX sixteenth pass).
            if framedBlind, new.width > 0, new.height > 0 {
                framedBlind = false
                if untouched, !moved { frameStart(showing: selection) }
                return
            }
            // A bar that came after the first view (your plan loads on its
            // own) took room the framing counted on: "Show all" covered the
            // selected balloon on an iPhone 17 Pro at AX1 (UX fifteenth
            // pass). Frame again, unless someone has moved the map since.
            // Not for a hide's new card, which can be taller: the hide
            // holds the view (below).
            if untouched, old.height > 0, abs(new.height - old.height) > 20, !moved, shown.map(\.id) == framedIds {
                if new.height < PinRoom.sliver, old.height >= PinRoom.sliver {
                    // Into a sliver, the view stays, and the selected pick is
                    // followed once the map settles: framed again, a first
                    // view with nine picks and your dot turned into three
                    // picks a kilometer across as a plan bar landed on an
                    // iPhone SE at AX1 (UX nineteenth pass).
                    refollow = true
                } else {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { frameStart(showing: selection) }
                }
            } else if !untouched, !moved, old.height - new.height > 20 {
                // A held view keeps its center as a bar takes room at the
                // top, so what was near the top goes under it: the selected
                // balloon went 41 points under a plan bar that loaded after a
                // swipe on an iPhone SE (QA eighteenth pass). Follow it once
                // the map has settled. Only as the map loses height: more
                // room hides no pin.
                refollow = true
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            if showsUser { MapUserLocationButton() }
            MapCompass()
        }
        .onChange(of: showsShowAll ? leftOut : 0, initial: true) { _, count in outOfView = count }
        .onChange(of: isSliver, initial: true) { _, isSliver in sliver = isSliver }
        .onChange(of: showAllRequest) {
            untouched = false
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) { frameAll(selected: selection) }
        }
        // Framing all pins allows for their normal size; the selected one is
        // bigger, and would tuck under the area and vibe controls.
        .safeAreaPadding(.top, Space.xl)
        // The notice covers the map, not the cards: pins, the Maps logo and
        // following the cards all keep clear of it.
        .safeAreaPadding(.bottom, noticePad)
        .safeAreaInset(edge: .bottom) {
            if !shown.isEmpty {
                cards
                    // Over the map rather than pushing the cards up while it shows.
                    .overlay(alignment: .top) {
                        VStack(spacing: 0) { notice }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                // Padding only a map that stays roomy with it: a
                                // short one became a sliver, and MapKit refit the
                                // view into it, a flash twice as wide on an
                                // iPhone SE at AX1 (QA sixteenth pass). There it
                                // floats over the map, above the Maps logo and
                                // legal link, which it covered (QA seventeenth
                                // pass), and following keeps the selected pin
                                // above it.
                                let pad = height > 0 && mapSize.width > 0 && roomy(mapSize.height + noticePad - height) ? height : 0
                                // Only as it comes: more room hides no pin, and
                                // following as it went pulled back a map you'd
                                // panned away (QA fourteenth pass).
                                if pad > noticePad { refollow = true }
                                holdContent(pad - noticePad, proxy)
                                let floatsHigher = height - pad > noticeHeight - noticePad
                                noticePad = pad
                                noticeHeight = height
                                if floatsHigher, let id = selection, let pick = shown.first(where: { $0.id == id }) {
                                    Task { follow(pick, proxy: proxy) }
                                }
                            }
                            .alignmentGuide(.top) { $0[.bottom] }
                            .offset(y: -noticeLift)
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
        // Coming back from a place keeps the view as it was: a bar that
        // changes later doesn't frame it again.
        .onDisappear { untouched = false }
        .onChange(of: selection) { old, new in
            // Tapping the map away from a pin clears MapKit's selection: keep
            // the cards on a pick.
            if new == nil, let old {
                selection = old
            } else if let new, let index = shown.firstIndex(where: { $0.id == new }) {
                declutter(selected: new) { proxy.convert($0, to: .local) }
                EventLogger.shared.impression(venueId: shown[index].venue.id, surface: .map, requestId: requestId, position: ranks[shown[index].venue.id] ?? index)
                if reframed {
                    reframed = false
                } else {
                    untouched = false
                    follow(shown[index], proxy: proxy)
                }
            }
        }
        .onChange(of: picks.map(\.id)) { old, new in
            let removed = Set(old).subtracting(new), added = Set(new).subtracting(old)
            // One pick hidden: the map stays put, and if it was the selected
            // one, the pick that moves into its place is selected, not #1.
            if new.count == old.count - 1, removed.count == 1, added.isEmpty {
                hiddenId = removed.first
                untouched = false
                // Hold the view as it is: Undo's bar pads the map's bottom, and
                // MapKit would refit a framed rect into what's left. Framing
                // every pick again in what the bar leaves threw a short map out
                // to 30 km (UX fifteenth pass); there Undo floats over the map
                // instead. Picks the held view leaves out, "Show all" brings in.
                // Only a rect still on its way: a landed view is a camera
                // already, which MapKit keeps as the map resizes.
                if position.rect != nil, let camera = live.camera { position = .camera(camera) }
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
    /// center, so its own picks get the room, not the ones beyond it. A
    /// short map opens the same way: every pick fitted into it opened 13 to
    /// 28 km across on an iPhone SE at the default size, from Red Hook or
    /// Harlem (QA sixteenth pass).
    private func frameStart(showing id: String?) {
        let walks = shown.compactMap(\.walkMinutes).sorted()
        let reach = walks.count >= 3 ? max(20, walks[2] * 3 / 2) : 20
        let near = shown.filter { $0.id == id || ($0.walkMinutes ?? .max) <= reach }
        func rect(_ picks: [Pick], least: Double, top: Double? = nil) -> MKMapRect {
            var points = picks.map { (point: MKMapPoint($0.venue.coordinate), rise: $0.id == id ? PinRoom.selectedBalloon : PinRoom.balloon) }
            if let here { points.append((MKMapPoint(here), PinRoom.dot)) }
            return framing(points, least: least, top: top ?? topRoom)
        }
        var framed = near.count >= 3 ? near : shown
        var best = rect(framed, least: leastWidth)
        // Your dot clear of the selected balloon, which MapKit draws over
        // it: with #1 a few minutes' walk south of you, the first view hid
        // where you are (UX fourteenth pass). Zooming in parts them, so the
        // farthest picks go behind "Show all" until it clears, keeping three,
        // and the map may come closer than its usual kilometer: to 750 m
        // (the West Village cleared at 990), then 500 (#1 two minutes due
        // south still hid it at 750, UX fifteenth pass). Where three can't
        // clear it, the pin is about where you are, and the view keeps the
        // picks within a walk: going on down to the selected pick alone
        // showed Sunnyside's #1 and none of the six picks 4 to 9 minutes
        // away on an iPhone SE (UX seventeenth pass). Not on a sliver, which
        // centers the selected pick whatever the rest, and can leave your dot
        // out of view. A short map keeps no room across the top here: only
        // the location button is there, in a corner, and the room kept for
        // it stopped the map coming close enough.
        if !isSliver, showsUser, let here, let pin = shown.first(where: { $0.id == id })?.venue.coordinate, covers(best, pin: pin, dot: here) {
            let nearest = framed.sorted { ($0.walkMinutes ?? .max) < ($1.walkMinutes ?? .max) }
            search: for least in [leastWidth * 0.75, leastWidth * 0.5] {
                var fewer = nearest
                while true {
                    let tighter = rect(fewer, least: least, top: isRoomy ? nil : PinRoom.bare)
                    if !covers(tighter, pin: pin, dot: here) {
                        (framed, best) = (fewer, tighter)
                        break search
                    }
                    guard fewer.count > 3, let farthest = fewer.lastIndex(where: { $0.id != id }) else { break }
                    fewer.remove(at: farthest)
                }
            }
        }
        // A short map can't keep the room framing wants for the selected
        // balloon, which rose under the header in Greenpoint and Crown
        // Heights on an iPhone SE (UX seventeenth pass).
        if let pin = shown.first(where: { $0.id == id })?.venue.coordinate {
            best = clearing(best, pin: pin, keep: showsUser ? (here.map { [$0] } ?? []) : [])
        }
        place(best, leftOut: shown.count - framed.count, selected: id)
        untouched = true
    }

    /// Whether the selected pin's balloon would hide your dot with the map
    /// showing `rect`: the dot's center within 10 points of the balloon's
    /// round head (68 across, its center 48 above the pin's point), or on
    /// its stem.
    private func covers(_ rect: MKMapRect, pin: CLLocationCoordinate2D, dot: CLLocationCoordinate2D) -> Bool {
        guard mapSize.width > 0 else { return false }
        let scale = rect.width / mapSize.width
        let p = MKMapPoint(pin), d = MKMapPoint(dot)
        let dx = (d.x - p.x) / scale, dy = (d.y - p.y) / scale
        let head = PinRoom.selectedWidth / 2
        return hypot(dx, dy + 14 + head) < head + 10 || (abs(dx) < 12 && dy > -16 && dy < 8)
    }

    /// Every pick, the selected one with room for its big balloon and the
    /// rest for theirs. Swiping to a pick near the top then moves the map a
    /// little (`follow`): room for the big balloon over every pick kept the
    /// map still, but opened it several times wider than the picks (UX
    /// eleventh pass). Not MapKit's own framing: that fits what's on the
    /// map, and picks out of view are left off it.
    private func frameAll(selected id: String?) {
        var points = shown.map { (point: MKMapPoint($0.venue.coordinate), rise: $0.id == id ? PinRoom.selectedBalloon : PinRoom.balloon) }
        if let here { points.append((MKMapPoint(here), PinRoom.dot)) }
        place(framing(points, least: leastWidth, top: showsUser ? PinRoom.top : PinRoom.bare), leftOut: 0, selected: id)
    }

    /// Tall enough for the room at the top (the location button), the
    /// selected balloon and the picks' own room at once (254 points;
    /// `framing`, `frameStart`). An iPhone SE
    /// usually isn't (197 points), but with cards that have no reason line
    /// it is exactly that, and frames like a bigger phone (QA fifteenth pass).
    private var isRoomy: Bool { roomy(mapSize.height) }

    private func roomy(_ height: CGFloat) -> Bool {
        // No width yet: not measured. A measured map can be 0 tall, and read
        // as roomy (UX sixteenth pass).
        mapSize.width == 0 || height - PinRoom.bottom - PinRoom.top - PinRoom.selectedBalloon >= PinRoom.spread
    }

    /// How far a notice floating over the map sits above the cards: clear of
    /// the Maps logo and legal link at the bottom left. None where it pads
    /// the map, which moves them above it.
    private var noticeLift: CGFloat {
        noticeHeight > 0 && noticePad == 0 ? PinRoom.logo.height - Space.s : 0
    }

    /// Someone moved the map: a gesture, or the location button, after
    /// which the map follows you, and a bar loading late framed the first
    /// view over it (QA sixteenth pass).
    private var moved: Bool { position.positionedByUser || position.followsUserLocation }

    /// Measured, and under 40 points tall: no pin can be shown, and nothing
    /// is framed or followed until there's room.
    private var tooShort: Bool { mapSize.width > 0 && mapSize.height < 40 }

    /// Too short to keep the picks 40 points apart up and down even with no
    /// room for the controls or the selected balloon (under 112 points: an
    /// iPhone SE at accessibility sizes with a bar over it). `framing`
    /// centers the selected pick there instead.
    private var isSliver: Bool {
        mapSize.height > 0 && mapSize.height < PinRoom.sliver
    }

    /// "Show all" (in the area row) while pins are out of view, except on a
    /// sliver of map, which centers the selected pick whatever the rest.
    /// Without it, a short map's numbers with gaps read as missing picks
    /// (UX seventeenth pass; D-037).
    private var showsShowAll: Bool {
        leftOut > 0 && !isSliver
    }

    /// Where the dot is drawn: near you, the phone's own fix, since the
    /// anchor is the server's echo of a location rounded to about 100 m, and
    /// a disc kept clear of it sat on the dot (QA thirteenth pass); browsing,
    /// the area's center.
    private var here: CLLocationCoordinate2D? {
        showsUser ? (location.lastFix?.coordinate ?? anchor) : anchor
    }

    /// Never closer than about a kilometer across, so a tight cluster
    /// doesn't open at street level.
    private var leastWidth: Double {
        1000 * MKMapPointsPerMeterAtLatitude(shown.first?.venue.coordinate.latitude ?? 40.7)
    }

    private func place(_ rect: MKMapRect, leftOut: Int, selected id: String?) {
        guard !tooShort else { return }
        position = .rect(rect)
        framedIds = shown.map(\.id)
        framedBlind = mapSize.width == 0
        self.leftOut = leftOut
        // Where the pins will land, so none shows only to vanish once the map
        // settles, and how many will be out of view, as `countOutOfView` will
        // count them: picks left out of the framing can still be in view, and
        // "Show all" came and went as the map landed (QA eighteenth pass).
        if mapSize.width > 0 {
            let scale = rect.width / mapSize.width
            func screen(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
                let point = MKMapPoint(coordinate)
                return CGPoint(x: (point.x - rect.minX) / scale, y: (point.y - rect.minY) / scale)
            }
            self.leftOut = shown.filter { !inReach.contains(screen($0.venue.coordinate)) }.count
            declutter(selected: id) { screen($0) }
        }
    }

    /// Which picks get a pin. The selected one always does, at its size, and
    /// MapKit draws it on top; then rank decides: a pick whose balloon would
    /// sit on a kept one, on where you are, or under the location button
    /// or the Maps logo, is a ring until a zoom gives it room, and one out of
    /// view (under the cards, say) is left off. A ring a balloon would hide,
    /// or one on a pin's point, where it reads as part of that pin, moves
    /// just clear of it, so every pick in view shows. Swiping can turn a
    /// neighbor the big balloon covers into a ring beside it.
    private func declutter(selected: String?, point: (CLLocationCoordinate2D) -> CGPoint?) {
        let open = CGRect(origin: .zero, size: mapSize)
        guard !open.isEmpty else { return }
        // Just after some pans MapKit places no point for a moment, and every
        // pick read as off the map: all but the selected pin vanished until the
        // next swipe (QA fifteenth pass). Keep them as they are, with the
        // selected one a pin, until it can.
        guard shown.allSatisfy({ point($0.venue.coordinate) != nil }) else {
            if let selected { asDots.remove(selected); offMap.remove(selected) }
            return
        }
        // The controls, and the dot for where you are.
        var obstacles = controls(in: open)
        var youBox: CGRect?
        if showsUser, let here, let you = point(here) {
            youBox = CGRect(x: you.x - PinRoom.you / 2, y: you.y - PinRoom.you / 2, width: PinRoom.you, height: PinRoom.you)
            obstacles.append(youBox!)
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
        // Discs as drawn, best pick first: at their place, or at the nearest
        // spot within `PinRoom.reach` that nothing covers or reads as its
        // own (a balloon or a pin's point, a disc already drawn, a control,
        // the Maps logo, your location), never across your location from its
        // place. With none that close, it may lie over a disc already drawn,
        // most of a disc aside, so both numbers read; failing that it stays
        // at its place. A search with no such limit carried two discs about
        // 100 points east, past your location (UX thirteenth pass).
        let r = PinRoom.ring / 2
        // The controls with 8 points around them: a disc just beside "Show
        // all 10", when it was on the map, read as its badge (UX fourteenth
        // pass).
        var blocks = controls(in: open).map { $0.insetBy(dx: -8, dy: -8) } + (youBox.map { [$0] } ?? [])
        for pin in kept {
            blocks.append(pin.rect)
            let c = PinRoom.clear
            blocks.append(CGRect(x: pin.point.x - c, y: pin.point.y - c, width: 2 * c, height: 2 * c))
        }
        var moved: [String: CGSize] = [:], drawn: [CGRect] = []
        for pick in crowded {
            let home = CGRect(x: pick.point.x - r, y: pick.point.y - r, width: 2 * r, height: 2 * r)
            func reachable(_ way: CGSize, acrossYou: Bool) -> Bool {
                let at = home.offsetBy(dx: way.width, dy: way.height)
                guard open.contains(at), !blocks.contains(where: { $0.intersects(at) }) else { return false }
                // Not across your location: no part of the way through its
                // dot. A place under the dot moves off it the nearest way,
                // or every way would start inside it and the disc would stay
                // on the dot (QA thirteenth pass).
                guard !acrossYou, let youBox, way != .zero, !youBox.contains(pick.point) else { return true }
                return !passes(from: pick.point, by: way, over: youBox)
            }
            func spot(_ ways: [CGSize], acrossYou: Bool = false) -> CGSize? {
                let clear = ways.filter { reachable($0, acrossYou: acrossYou) }
                return clear.first { way in !drawn.contains { $0.insetBy(dx: -2, dy: -2).intersects(home.offsetBy(dx: way.width, dy: way.height)) } }
                    ?? clear.first { way in drawn.allSatisfy { hypot($0.midX - pick.point.x - way.width, $0.midY - pick.point.y - way.height) >= PinRoom.overlap } }
            }
            // Farther, then across your location, only where nothing nearer
            // will do: left at its place, a disc sat under the selected
            // balloon, out of sight, on an iPhone SE (QA fourteenth pass).
            let found = spot(PinRoom.offsets) ?? spot(PinRoom.farther) ?? spot(PinRoom.offsets + PinRoom.farther, acrossYou: true) ?? .zero
            let placed = home.offsetBy(dx: found.width, dy: found.height)
            if found != .zero { moved[pick.id] = found }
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

    /// Whether a disc moving straight from `start` by `way` passes over
    /// `box` anywhere on the way: exact, where eight samples along it missed
    /// a corner (QA fourteenth pass).
    private func passes(from start: CGPoint, by way: CGSize, over box: CGRect) -> Bool {
        var enters = 0.0, leaves = 1.0
        for (p, q) in [(-way.width, start.x - box.minX), (way.width, box.maxX - start.x), (-way.height, start.y - box.minY), (way.height, box.maxY - start.y)] {
            if p == 0 {
                if q < 0 { return false }
            } else if p < 0 {
                enters = max(enters, q / p)
            } else {
                leaves = min(leaves, q / p)
            }
            if enters > leaves { return false }
        }
        return true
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
        let open = inReach
        // No point placed yet isn't out of view: it read 10 for a moment as
        // Undo's bar landed (QA fifteenth pass).
        let points = shown.map { proxy.convert($0.venue.coordinate, to: .local) }
        guard !points.contains(where: { $0 == nil }) else { return }
        leftOut = points.filter { !open.contains($0!) }.count
    }

    /// The open map and what Undo's bar covers where it pads the map: a pin
    /// just under it is in view a moment later, as `follow` has it. Counted
    /// out, "Show all 10" came a second after Undo on an iPhone 17 Pro and
    /// left with it (UX nineteenth pass).
    private var inReach: CGRect {
        CGRect(x: 0, y: 0, width: mapSize.width, height: mapSize.height + noticePad)
    }

    /// What's drawn over the open map: the Maps logo and legal link at the
    /// bottom left, and the location button at the top right.
    private func controls(in open: CGRect) -> [CGRect] {
        var all = [CGRect(x: 0, y: open.maxY - PinRoom.logo.height, width: PinRoom.logo.width, height: PinRoom.logo.height)]
        if showsUser { all.append(CGRect(x: open.maxX - 66, y: 0, width: 66, height: PinRoom.locationButton)) }
        return all
    }

    /// The room kept at the top: the location button needs it, and without
    /// it the picks get it, which matters when a bar over the map leaves it
    /// short.
    private var topRoom: Double { showsUser ? PinRoom.top : PinRoom.bare }

    /// The part of the map to show so every point's balloon fits in the open
    /// map below the top's controls, whatever the zoom, and never closer
    /// than `least` (map points) across. MapKit fits a `.rect` to the open
    /// map: the rect returned is all of it at the chosen scale, so it lands
    /// as computed.
    private func framing(_ points: [(point: MKMapPoint, rise: Double)], least: Double, top: Double) -> MKMapRect {
        let box = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1.point, size: MKMapSize(width: 0, height: 0))) }
        let width = mapSize.width, height = mapSize.height
        guard width > 0, height > 0 else {
            // Before the map has a size: a share of the box.
            let dx = max(box.width * 0.2, (least - box.width) / 2), dy = max(box.height * 0.2, (least - box.height) / 2)
            return box.insetBy(dx: -dx, dy: -dy)
        }
        // A sliver of map can't fit the picks up and down: fitting them
        // anyway showed the Atlantic (UX fifteenth pass). The selected pick
        // (the biggest balloon) goes in the middle, `least` across, just
        // above the cards (where `follow` keeps a pin there), so its balloon
        // rises whole into the map; the Maps logo is off to the side. The
        // cards have the rest, and following them pans at this width.
        if isSliver {
            let center = points.max { $0.rise < $1.rise }?.point ?? MKMapPoint(x: box.midX, y: box.midY)
            let scale = least / width
            return MKMapRect(x: center.x - width / 2 * scale, y: center.y - (height - PinRoom.bare) * scale, width: least, height: height * scale)
        }
        // A map too short to keep the picks `PinRoom.spread` up and down (a
        // small phone, a bar over it, large text) gives up room in turn: the
        // top's first (pins under the location button turn into discs, and
        // `frameStart` moves the selected balloon clear of it), then the
        // selected pick's big balloon. It framed ten picks a kilometer apart
        // 4 km across on an iPhone SE with a bar (QA twelfth pass). The other
        // way round, the selected balloon rose under the header on an SE
        // (UX seventeenth pass).
        // Across, each point keeps its own room at the sides: the selected
        // balloon is 68 wide, and with the others' 36 it touched the screen's
        // edge (UX thirteenth pass). Taken before a short map gives up its
        // height, or it was 2 points from the edge there (QA fourteenth
        // pass).
        let sides = points.map { $0.rise >= PinRoom.selectedBalloon ? PinRoom.selectedWidth / 2 + 8 : PinRoom.side }
        var top = top, points = points
        let spread = { height - PinRoom.bottom - top - (points.map(\.rise).max() ?? 0) }
        if spread() < PinRoom.spread { top = PinRoom.bare }
        if spread() < PinRoom.spread { points = points.map { ($0.point, min($0.rise, PinRoom.balloon)) } }
        // Map points per screen point: the box fits across between the
        // sides' room, and each point between its own room above and the
        // bottom's, never under 40 points (a sliver is centered instead).
        var scale = least / width
        for (i, p) in points.enumerated() {
            for (j, q) in points.enumerated() where p.point.x > q.point.x {
                scale = max(scale, (p.point.x - q.point.x) / max(40, width - sides[i] - sides[j]))
            }
            scale = max(scale, (box.maxY - p.point.y) / max(40, height - PinRoom.bottom - top - p.rise))
        }
        guard scale > 0 else { return box }
        // Centered across, and in the middle of the room left up and down;
        // where there isn't room for it all, every pick stays above the
        // cards, so "Show all" never shows after showing all.
        let lowestTop = box.maxY - (height - PinRoom.bottom) * scale
        let highestTop = points.map { $0.point.y - (top + $0.rise) * scale }.min() ?? box.minY
        let y = lowestTop <= highestTop ? (lowestTop + highestTop) / 2 : lowestTop
        let leftmost = zip(points, sides).map { $0.point.x - (width - $1) * scale }.max() ?? box.minX
        let rightmost = zip(points, sides).map { $0.point.x - $1 * scale }.min() ?? box.minX
        return MKMapRect(x: (leftmost + rightmost) / 2, y: y, width: width * scale, height: height * scale)
    }

    /// A swiped-to card's pin can be off screen, under the cards or under a
    /// control: move the map, at the same zoom, the least that shows its pin
    /// and its big balloon clear of the controls, or zoom out when that would
    /// be a long way (`leastMove`). Works from the camera as it is mid-move,
    /// so quick swipes in a row each land on their pin.
    private func follow(_ pick: Pick, proxy: MapProxy, tries: Int = 8) {
        guard let camera = live.camera, mapSize.width > 0 else { return }
        // A map with no room to show a pin: fitting one into it zoomed out
        // to the continent (UX sixteenth pass). Follow once it has room.
        guard !tooShort else {
            refollow = true
            return
        }
        let open = CGRect(origin: .zero, size: mapSize)
        // Not yet placed (just after some pans): don't guess, try again
        // shortly while it's still the selected pick. Giving up left the next
        // pin unfollowed, a sliver under the cards (QA fifteenth pass).
        guard let point = proxy.convert(pick.venue.coordinate, to: .local) else {
            guard tries > 0 else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard selection == pick.id else { return }
                declutter(selected: pick.id) { proxy.convert($0, to: .local) }
                follow(pick, proxy: proxy, tries: tries - 1)
            }
            return
        }
        // Off the map (past an edge, or under the cards), not just under a
        // control: zoom out to it with what's in view, and you if you are,
        // so a far pick shows how far it is. Panning parked a 37-minute pick
        // in a corner, with you and most picks out of view (UX fourteenth
        // pass).
        // Just under Undo's bar where it pads the map, a pin is a short pan
        // away: zooming out to it widened the view for good after a hide on
        // an iPhone 17 Pro (QA sixteenth pass).
        let underNotice = point.y > open.maxY && point.y <= open.maxY + noticePad && point.x >= 0 && point.x <= open.maxX
        if !open.contains(point), !underNotice {
            func inView(_ coordinate: CLLocationCoordinate2D) -> Bool {
                proxy.convert(coordinate, to: .local).map(open.contains) ?? false
            }
            // On a short map only the pick and you, in view or not, or
            // browsing, where you were looking: with every pick in view too,
            // a far card in Harlem opened 35 km across on an iPhone SE (QA
            // seventeenth pass), and with the pick alone, zoomed in, it
            // opened at street level with nothing else (UX eighteenth pass).
            // "Show all" says the rest are out of view.
            var points = (isRoomy ? shown.filter { $0.id != pick.id && inView($0.venue.coordinate) } : []).map { (point: MKMapPoint($0.venue.coordinate), rise: PinRoom.balloon) }
            points.append((MKMapPoint(pick.venue.coordinate), PinRoom.selectedBalloon))
            var keep: [CLLocationCoordinate2D] = []
            if showsUser, let here, inView(here) || !isRoomy {
                points.append((MKMapPoint(here), PinRoom.dot))
                keep.append(here)
            } else if !isRoomy {
                // And kept there as `clearing` moves the balloon clear: moved
                // off, a far swipe browsing South Richmond Hill on an iPhone
                // SE at AX1 left the pick alone, 8.4 km across (QA nineteenth
                // pass).
                points.append((MKMapPoint(camera.centerCoordinate), 0))
                keep.append(camera.centerCoordinate)
            }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                position = .rect(clearing(framing(points, least: widthNow(proxy, open: open), top: topRoom), pin: pick.venue.coordinate, keep: keep))
            }
            return
        }
        // On a short map, a pan keeps your dot in view where it is: one that
        // took a far pick's balloon clear of the location button dropped you
        // off the other side as a plan bar landed after a swipe on an iPhone
        // SE (UX nineteenth pass). With no pan that does, zoom out (below),
        // which keeps you. Not on a sliver, which keeps the selected pin
        // just above the cards and offers the list (B-52).
        var you: [CGPoint] = []
        if showsUser, !isRoomy, !isSliver, let here, let dot = proxy.convert(here, to: .local), open.insetBy(dx: 8, dy: 8).contains(dot) {
            you = [dot]
        }
        // A pan of more than half the map would leave little of the old view
        // (from the first view, the next pick across the canal, say), and
        // with no move that fits, zoom out to show the pin and where you
        // were looking instead.
        guard let move = leastMove(point, in: open, keep: you) else {
            var points: [(point: MKMapPoint, rise: Double)] = [(MKMapPoint(camera.centerCoordinate), 0), (MKMapPoint(pick.venue.coordinate), PinRoom.selectedBalloon)]
            // And you, where you're in view: without, a 117-point map moved
            // to the pick alone and left you and nine picks out of view (QA
            // eighteenth pass).
            var keep: [CLLocationCoordinate2D] = []
            if showsUser, let here, proxy.convert(here, to: .local).map(open.contains) ?? false {
                points.append((MKMapPoint(here), PinRoom.dot))
                keep.append(here)
            }
            // Out, never in: at least as wide as the view now.
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                position = .rect(clearing(framing(points, least: widthNow(proxy, open: open), top: topRoom), pin: pick.venue.coordinate, keep: keep))
            }
            return
        }
        if move == .zero { return }
        // The pin goes where the map now has the spot it should move to.
        guard let target = proxy.convert(CGPoint(x: point.x + move.width, y: point.y + move.height), from: .local) else { return }
        let pin = pick.venue.coordinate
        let center = CLLocationCoordinate2D(
            latitude: camera.centerCoordinate.latitude + pin.latitude - target.latitude,
            longitude: camera.centerCoordinate.longitude + pin.longitude - target.longitude
        )
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
            position = .camera(MapCamera(centerCoordinate: center, distance: camera.distance, heading: camera.heading, pitch: camera.pitch))
        }
    }

    /// The least move of the map, at the same zoom, that shows the selected
    /// balloon whole with its pin at `point`: inside the map's sides and top,
    /// clear of the controls and above the cards (and Undo's bar where it
    /// floats over the map), and on a sliver just above the cards. Points in
    /// `keep` stay on the map. Nil where every such move is more than half
    /// the map. A short map once moved only for a pin off it, since the
    /// balloon couldn't clear "Show all" there (UX thirteenth pass); with
    /// that in the area row, checking only the pin left a far pick's balloon
    /// half off the screen or under the location button (UX seventeenth pass).
    private func leastMove(_ point: CGPoint, in open: CGRect, keep: [CGPoint] = []) -> CGSize? {
        // Above Undo's bar where it floats over the map.
        let floating = noticeHeight - noticePad + noticeLift
        let margin = 8.0, gap = 4.0
        let lowest = open.maxY - (floating > 0 ? floating + margin : isSliver ? PinRoom.bare : PinRoom.bottom)
        // No room for the whole balloon above that (a sliver, or a short map
        // with Undo over it): the pin goes just above, where most of it shows.
        // Holding out for the whole balloon zoomed out after a hide on an
        // iPhone SE at AX1.
        let low = isSliver || lowest < PinRoom.selectedBalloon
        let controls = controls(in: open)
        func balloon(_ at: CGPoint) -> CGRect {
            CGRect(x: at.x - PinRoom.selectedWidth / 2, y: at.y - PinRoom.selectedBalloon, width: PinRoom.selectedWidth, height: PinRoom.selectedBalloon)
        }
        func fits(_ move: CGSize) -> Bool {
            let at = CGPoint(x: point.x + move.width, y: point.y + move.height)
            guard at.x >= margin, at.x <= open.maxX - margin, at.y >= margin, at.y <= lowest else { return false }
            // On a sliver the balloon shows whole only from just above the
            // cards, where framing puts it: a pin near the top kept it cut
            // under the bar (QA sixteenth pass). It can't fit up and down
            // there, but keeps off the sides and the location button.
            if low, at.y < lowest - margin { return false }
            let shape = balloon(at)
            guard shape.minX >= margin, shape.maxX <= open.maxX - margin, low || shape.minY >= 0, !controls.contains(where: { $0.intersects(shape) }) else { return false }
            let inside = open.insetBy(dx: margin, dy: margin)
            return keep.allSatisfy { inside.contains(CGPoint(x: $0.x + move.width, y: $0.y + move.height)) }
        }
        if fits(.zero) { return .zero }
        // Moves that each just clear one limit, alone or two together.
        let shape = balloon(point)
        var xs = [0, margin - point.x, open.maxX - margin - point.x, margin - shape.minX, open.maxX - margin - shape.maxX]
        var ys = [0, margin - point.y, lowest - point.y, -shape.minY]
        // Every control showing, not only those over the balloon now: a move
        // clear of one could end under another, and the least move was
        // missed (QA fourteenth pass).
        for control in controls {
            xs += [control.minX - gap - shape.maxX, control.maxX + gap - shape.minX]
            ys += [control.maxY + gap - shape.minY, control.minY - gap - point.y]
        }
        return xs.flatMap { x in ys.map { CGSize(width: x, height: $0) } }
            .filter { abs($0.width) <= open.width / 2 && abs($0.height) <= open.height / 2 && fits($0) }
            .min { hypot($0.width, $0.height) < hypot($1.width, $1.height) }
    }

    /// Whether the selected balloon shows whole with its pin at `point`: up
    /// to the header (the open map starts `PinRoom.underHeader` below it),
    /// above the cards and Undo's bar where it floats, inside the sides and
    /// clear of the controls. Looser than `leastMove`, which keeps room the
    /// framing wants, for a view that should stay where it is.
    private func shows(balloonAt point: CGPoint, in open: CGRect) -> Bool {
        let floating = noticeHeight - noticePad + noticeLift
        let lowest = open.maxY - (floating > 0 ? floating : 0) - PinRoom.bare
        let drawn = CGRect(x: point.x - PinRoom.selectedWidth / 2, y: point.y - PinRoom.selectedDrawn, width: PinRoom.selectedWidth, height: PinRoom.selectedDrawn)
        return point.y <= lowest && drawn.minY >= -PinRoom.underHeader && drawn.minX >= 0 && drawn.maxX <= open.maxX
            && !controls(in: open).contains(where: { $0.intersects(drawn) })
    }

    /// `rect` moved the least that shows the selected balloon whole at `pin`,
    /// clear of the controls, with `keep` still on the map (`leastMove`), as
    /// a swipe would move it: on a short map framing gives up the balloon's
    /// room, and a far pick zoomed out to on an iPhone SE kept its balloon
    /// under the location button (UX seventeenth pass). Picks this moves out
    /// of view, "Show all" brings in. Where no move that small fits, zoomed
    /// out a step at a time: keeping your dot in view, none fitted Red
    /// Hook's #8 on an iPhone SE, and its balloon stayed under the location
    /// button (UX eighteenth pass) or the header (QA eighteenth pass).
    /// Unmoved where none fits even twice as wide.
    private func clearing(_ rect: MKMapRect, pin: CLLocationCoordinate2D, keep: [CLLocationCoordinate2D]) -> MKMapRect {
        guard mapSize.width > 0, rect.width > 0 else { return rect }
        for zoom in [1.0, 1.2, 1.4, 2.0] {
            let step = rect.insetBy(dx: -rect.width * (zoom - 1) / 2, dy: -rect.height * (zoom - 1) / 2)
            let scale = step.width / mapSize.width
            func screen(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
                let point = MKMapPoint(coordinate)
                return CGPoint(x: (point.x - step.minX) / scale, y: (point.y - step.minY) / scale)
            }
            guard let move = leastMove(screen(pin), in: CGRect(origin: .zero, size: mapSize), keep: keep.map(screen)) else { continue }
            return step.offsetBy(dx: -move.width * scale, dy: -move.height * scale)
        }
        return rect
    }

    /// Whether the map shows `target`: as wide, over the same span across.
    /// What MapKit reports runs under the controls and cards too, so its
    /// height isn't compared.
    private func landed(_ shown: MKMapRect, on target: MKMapRect) -> Bool {
        target.width > 0 && abs(shown.width - target.width) <= target.width * 0.02 && abs(shown.midX - target.midX) <= target.width * 0.05
    }

    /// How wide the map shows now, in map points across the screen, which on
    /// a turned map isn't west to east.
    private func widthNow(_ proxy: MapProxy, open: CGRect) -> Double {
        guard let left = proxy.convert(CGPoint(x: 0, y: open.midY), from: .local),
              let right = proxy.convert(CGPoint(x: open.maxX, y: open.midY), from: .local) else { return 0 }
        let l = MKMapPoint(left), r = MKMapPoint(right)
        return hypot(r.x - l.x, r.y - l.y)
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
                    Button {
                        untouched = false
                        open(pick)
                    } label: {
                        // Compact from the largest standard size up, so the
                        // cards leave room for the map: at xxxLarge they were
                        // taller than at AX1, and an iPhone SE's map with a
                        // two-line bar a sliver (UX eighteenth pass).
                        PickCard(pick: pick, style: typeSize >= .xxxLarge ? .compact : .standard, showsWalk: showsWalk, rank: index + 1)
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
/// map; a crowded pick's disc is 20 across, moves at most 48 to find room
/// (`reach`), and one less than 6 from a pin's point reads as part of it. Your location's dot is about 12, and a pin over the 28
/// around it would hide it. The top 76 hold the location button (its
/// bottom is about 68 down); without it, 8 will do. The Maps
/// logo and legal link take about 108 by 36 at the bottom left, and the
/// bottom 28 keep the lowest pins off their row. Only the selected pin's
/// name shows, where it fits, so framing keeps no room for names. The picks
/// keep at least 60 up and down before any of the rest (`framing`): at
/// 80, an iPhone 17 Pro at the largest text with a bar over the map (264
/// tall) gave up the selected balloon's room, and the balloon reached under
/// "Show all", then on the map. A map too short for the top's room and the
/// selected balloon together (under 254: an iPhone SE, unless its cards
/// have no reasons) gives up the top's (`framing`).
/// Measured in the simulator, default text size.
private enum PinRoom {
    static let top = 76.0, side = 36.0, bottom = 28.0, bare = 8.0
    /// Between the header and the open map: the map's top padding (24) and
    /// the inset's own spacing (8), measured on an iPhone SE (QA twentieth
    /// pass).
    static let underHeader = 32.0
    static let locationButton = 72.0
    static let logo = CGSize(width: 108, height: 36)
    static let balloon = 36.0, selectedBalloon = 90.0, dot = 12.0
    /// What's drawn of the selected balloon above its pin, measured (QA
    /// twentieth pass): `selectedBalloon` keeps 9 more as room.
    static let selectedDrawn = 81.0
    static let balloonWidth = 32.0, selectedWidth = 68.0
    static let ring = 20.0, clear = 6.0, you = 28.0
    static let spread = 60.0
    /// Under this a map is a sliver: the picks can't keep 40 apart up and
    /// down with only the bottom's room, a pin's balloon and 8 at the top.
    static let sliver = bottom + bare + balloon + 40
    /// How far a disc may move from its place: off the middle of the
    /// selected balloon (34 + 10 + 2) and no farther. Where it lies over
    /// another disc, their centers stay 15 apart, so both numbers read.
    static let reach = 48.0, overlap = 15.0

    /// Ways a disc can move, nearest first: rings 4 points apart out to
    /// `reach`, about 8 points between tries on a ring, level ones first.
    static let offsets: [CGSize] = [.zero] + rings(from: 4, through: reach)
    /// Out to twice that, for a disc with nowhere nearer.
    static let farther = rings(from: reach + 4, through: 2 * reach)

    private static func rings(from first: Double, through last: Double) -> [CGSize] {
        var all: [CGSize] = []
        for ring in stride(from: first, through: last, by: 4.0) {
            let count = max(8, Int((2 * .pi * ring / 8).rounded()))
            let around = (0..<count).map { k -> CGSize in
                let angle = Double(k) / Double(count) * 2 * .pi
                return CGSize(width: ring * cos(angle), height: ring * sin(angle))
            }
            all += around.sorted { abs($0.height) < abs($1.height) }
        }
        return all
    }
}
