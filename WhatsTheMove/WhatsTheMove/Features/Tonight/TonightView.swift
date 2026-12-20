//
//  TonightView.swift
//  WhatsTheMove
//
//  "Where should I go?" Picks open tonight near you (or in any neighborhood),
//  each with the reasons it fits. Handles every location state: allowed,
//  approximate, not asked, denied, outside NYC, and browsing another area.
//

import SwiftUI
import CoreLocation
import MapKit

struct TonightView: View {
    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    /// "" means near me. A chosen neighborhood sticks until changed.
    @AppStorage("tonight.areaSlug") private var areaSlug = ""
    @State private var vibe: String?
    /// Chips worth offering where we're looking, from the last load.
    @State private var availableVibes: [String]?
    @State private var response: PicksResponse?
    @State private var error: APIError?
    @State private var loadsInFlight = 0
    @State private var loadedAt: Date?
    /// The area, vibe and location access the list was loaded for.
    @State private var loadedKey: String?
    /// What you're committed to tonight, pinned at the top.
    @State private var myPlan: Plan?
    @State private var showingFavorites = false
    @State private var usedFallbackArea = false
    /// List or map: the last one chosen. The map shows what the list has
    /// above its picks as one-row bars, and offers a group vote (B-48).
    @AppStorage("tonight.showsMap") private var showingMap = false
    @State private var showingAreaPicker = false
    @State private var showingGroupVote = false
    @State private var checkIns: [CheckIn] = []
    /// "How was it?" from the map: the card, in a sheet.
    @State private var ratingCheckIn: OpenCheckIn?
    /// The place the last check-in reminder tapped was about: rated before
    /// the app goes to the background, it counts as the reminder's (B-51).
    @State private var remindedVenueId: String?
    @State private var path = NavigationPath()
    @State private var debugVenueId: String?
    /// The place just hidden from the list, for Undo.
    @State private var hidden: HiddenPick?
    /// Picks out of the map's view, for "Show all" in the area row, and a
    /// count of its taps for the map to act on (`TonightMap`).
    @State private var mapOutOfView = 0
    @State private var showAllRequest = 0
    /// The map is a sliver (an iPhone SE at accessibility sizes with a bar
    /// over it): the area row offers the list (`showList`).
    @State private var mapIsSliver = false
    #if DEBUG
    @State private var debugHid = false
    @State private var debugApplied = false
    #endif
    /// Undo didn't go through: the bar says so and offers it again.
    @State private var undoFailed = false
    /// Each pick's rank as served (0 is first), for the events that report
    /// it: hiding a pick mustn't shift the ranks of those below it.
    @State private var servedRanks: [String: Int] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where to look when location isn't available and no area was chosen.
    static let fallbackArea = "east-village"

    private var loadKey: String { "\(areaSlug)|\(vibe ?? "")|\(location.access)|\(session.listCounter)" }
    /// Whether every pick's hours still say what they said when the list
    /// loaded: "Closes in 15 min" doesn't, 15 minutes on.
    private var hoursHold: Bool {
        guard let response, let loadedAt else { return false }
        let minutes = Int(Date().timeIntervalSince(loadedAt) / 60)
        return !response.items.contains { ($0.hours.minutesUntilChange ?? .max) <= minutes }
    }
    private var voiceOverOn: Bool {
        #if DEBUG
        if DebugLaunch.voiceOver { return true }
        #endif
        return voiceOverEnabled
    }
    private var isLoading: Bool { loadsInFlight > 0 }
    /// The map, or the map waiting for its first picks. An empty list, or a
    /// first load that failed, shows the list.
    private var mapShown: Bool { showingMap && (response.map { !$0.items.isEmpty } ?? (error == nil)) }
    /// Pull to refresh shows the system's spinner over the same list, so the
    /// list stays at full strength and the header's spinner stays hidden, but
    /// a new area or vibe chosen meanwhile still shows its load.
    @State private var refreshing = false
    private var showsUpdating: Bool { loadsInFlight > (refreshing ? 1 : 0) }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if showingMap, let response, !response.items.isEmpty {
                    TonightMap(picks: response.items, listKey: loadedKey ?? "", requestId: response.requestId, ranks: servedRanks, showsUser: areaSlug.isEmpty && !usedFallbackArea, showsWalk: response.anchor.kind == "location", anchor: response.anchor.coordinate, outOfView: $mapOutOfView, sliver: $mapIsSliver, showAllRequest: showAllRequest) { pick in
                        path.append(pick.venue)
                    } notice: {
                        // With a bar on top, Undo takes its place (`mapNotices`).
                        // Over a map, text stops growing where the map's other text does (D-033).
                        // It fades: the header's height mustn't animate over
                        // the map (below), but with no animation at all, Undo
                        // blinked out (UX eighteenth pass).
                        VStack(spacing: 0) {
                            if mapBars.isEmpty { undoBar(.overCards).dynamicTypeSize(...DynamicTypeSize.accessibility1) }
                        }
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: hidden?.venue.id)
                    }
                    .safeAreaInset(edge: .top) { mapHeader }
                } else if mapShown {
                    // The map's first load: a map, so it doesn't open on the
                    // list's placeholders and then jump (UX eleventh pass).
                    MapLoading(center: loadingCenter, fallback: fallbackCenter, showsUser: areaSlug.isEmpty && location.access == .allowed)
                        .safeAreaInset(edge: .top) { mapHeader }
                } else {
                    list
                }
            }
            // Undo after hiding a place from its page. The map shows it just
            // above its cards instead.
            .safeAreaInset(edge: .bottom) {
                if !mapShown { undoBar(.screenBottom) }
            }
            // Not over the map: Undo in a bar's place changes the header's
            // height, and animated, that left MapKit's camera reading a
            // different height from the map's own, so the view zoomed out
            // 1.6 times while Undo showed and in again after (QA seventeenth
            // pass; an iPhone 17 Pro at AX1, the zoom measured with a probe).
            .animation(reduceMotion || mapShown ? nil : .spring(duration: 0.3), value: hidden?.venue.id)
            .navigationTitle("Tonight")
            .navigationBarTitleDisplayMode(showingMap ? .inline : .automatic)
            .toolbar { toolbar }
            .navigationDestination(for: Venue.self) { venue in
                VenueDetailView(
                    venueId: venue.id,
                    surface: showingMap ? .map : .tonight,
                    requestId: response?.requestId,
                    position: servedRanks[venue.id],
                    preview: venue,
                    onViewerChange: { viewer in update(venueId: venue.id) { $0.viewer = viewer } },
                    onHide: { hiddenVenue, wasSaved, requestId, position in
                        let listId = response?.requestId
                        let removed = removePick(hiddenVenue.id)
                        undoFailed = false
                        hidden = HiddenPick(venue: hiddenVenue, wasSaved: wasSaved, requestId: requestId, position: position, pick: removed?.pick, index: removed?.index ?? 0, listId: listId)
                    }
                )
            }
            // This also runs on coming back from a place or another tab: the
            // list stays as it was, unless it's for another area or vibe, your
            // vibes, favorites, friends or blocks changed, it failed, it's over
            // 15 minutes old, or an hours label has passed. A new list there
            // would move the map and lose a hidden pick's place.
            .task(id: loadKey) {
                if loadedKey == loadKey, error == nil, let loadedAt, Date().timeIntervalSince(loadedAt) < 15 * 60, hoursHold { return }
                await load()
            }
            // A check-in reminder tapped, now or to launch the app: the list
            // has the card at the top, and the map (or its first load) opens
            // it in a sheet. A place's page or another sheet would cover it.
            .task(id: CheckInRequests.shared.count) {
                let requested = CheckInRequests.shared.take()
                if requested {
                    path = NavigationPath()
                    let covered = showingGroupVote || showingAreaPicker || showingFavorites
                    showingGroupVote = false
                    showingAreaPicker = false
                    showingFavorites = false
                    // One sheet at a time: wait for the other to go.
                    if covered { try? await Task.sleep(for: .milliseconds(600)) }
                }
                await loadCheckIns()
                // The reminder's own place: Friday's and Saturday's can both be
                // open. One rated since opens nothing: another night's question
                // isn't what was tapped, and was counted as the reminder's (QA
                // fifteenth pass). Debug launches name no place.
                let wanted = CheckInRequests.shared.venueId
                let reminded = wanted == nil ? checkIns.first : checkIns.first { $0.venue.id == wanted }
                if requested { remindedVenueId = reminded?.venue.id }
                if requested, mapShown, let reminded { openCheckIn(reminded) }
                #if DEBUG
                if DebugLaunch.sheet == "checkIn", let first = checkIns.first { openCheckIn(first) }
                #endif
            }
            .task(id: session.changeCounter) { await loadPlan() }
            // Coming back to the app later in the night: show tonight as it is now.
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { remindedVenueId = nil }
                guard phase == .active, let loadedAt, Date().timeIntervalSince(loadedAt) > 15 * 60 || !hoursHold else { return }
                Task {
                    await load()
                    await loadCheckIns()
                    await loadPlan()
                }
            }
            .navigationDestination(item: $debugVenueId) { id in
                VenueDetailView(venueId: id, surface: .tonight)
            }
            #if DEBUG
            .onAppear {
                // Once: this runs again each time a place's page closes.
                guard !debugApplied else { return }
                debugApplied = true
                if DebugLaunch.tab == nil || DebugLaunch.tab == .tonight { debugVenueId = DebugLaunch.venueId }
                // A scripted launch says list or map; a plain one keeps the last.
                if DebugLaunch.showsMap || DebugLaunch.tab != nil { showingMap = DebugLaunch.showsMap }
                showingGroupVote = DebugLaunch.sheet == "groupVote"
                showingAreaPicker = DebugLaunch.sheet == "area"
                if DebugLaunch.reminderTap {
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        CheckInRequests.shared.bump(venueId: nil)
                    }
                }
                if DebugLaunch.roundTrip {
                    Task {
                        try? await Task.sleep(for: .seconds(4))
                        // The map's selected pick, as a person would tap its card.
                        let rank = (DebugLaunch.mapPick ?? 1) - 1
                        if let items = response?.items, items.indices.contains(rank) { path.append(items[rank].venue) }
                        try? await Task.sleep(for: .seconds(3))
                        if !path.isEmpty { path.removeLast() }
                    }
                }
            }
            #endif
            .sheet(isPresented: $showingAreaPicker) {
                AreaPicker(selection: $areaSlug, allowsNearMe: true)
            }
            .sheet(isPresented: $showingGroupVote) {
                NewGroupVoteView(initialArea: areaSlug)
            }
            // Swiped away after rating, the card's done isn't called: the
            // server leaves rated check-ins out, so ask it again.
            // A reminder can open it over the map's first load; if the
            // picks then come back empty or fail, the list shows the card
            // instead (QA twelfth pass).
            .onChange(of: mapShown) { _, shown in
                if !shown { ratingCheckIn = nil }
            }
            .sheet(item: $ratingCheckIn, onDismiss: { Task { await loadCheckIns() } }) { open in
                CheckInSheet(checkIn: open.checkIn, surface: open.surface) {
                    checkIns.removeAll { $0.id == open.checkIn.id }
                    ratingCheckIn = nil
                }
            }
            .sheet(isPresented: $showingFavorites) {
                NavigationStack {
                    // Saving them reloads the list (noteListChange).
                    FavoritesPicker(purpose: .later) {
                        showingFavorites = false
                    }
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // The list offers it after the first pick.
        if mapShown {
            ToolbarItem(placement: .topBarTrailing) {
                // Words: a people glyph sits too close to the Friends tab's.
                Button("Group vote") { showingGroupVote = true }
                    .accessibilityHint("Starts a vote friends answer from a link")
            }
            // Its own glass, apart from the list button: they do different things.
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                withAnimation { showingMap.toggle() }
            } label: {
                Label(showingMap ? "Show list" : "Show map", systemImage: showingMap ? "list.bullet" : "map")
            }
            // While the picks load either view can wait for them.
            .disabled(response?.items.isEmpty == true)
        }
    }

    // MARK: - List

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                header
                notices
                if let myPlan {
                    PlanBanner(plan: myPlan) { path.append(myPlan.venue) }
                }
                ForEach(checkIns) { checkIn in
                    CheckInCard(checkIn: checkIn, surface: checkIn.venue.id == remindedVenueId ? "reminder" : "tonight") {
                        withAnimation { checkIns.removeAll { $0.id == checkIn.id } }
                    }
                }
                content
            }
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.xl)
        }
        .background(Color.wtmPage)
        .refreshable {
            refreshing = true
            defer { refreshing = false }
            await load()
        }
    }

    /// The same area and vibe controls as the list, over the map, with the
    /// most urgent of what the list has above its picks. Text over a map
    /// stops growing at the first accessibility size, or the controls and
    /// card would cover it; the list and the venue page still grow all the way.
    private var mapHeader: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            mapNotices
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.s)
        .background(.bar)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// The area control, and at the end of its row the map's "Show all" in
    /// one form (`showAll`), or the spinner while a new list loads.
    private func areaRow(_ form: ShowAllForm, name: String? = nil) -> some View {
        HStack(spacing: Space.s) {
            Button {
                showingAreaPicker = true
            } label: {
                HStack(spacing: Space.xs) {
                    Image(systemName: areaSlug.isEmpty && !usedFallbackArea ? "location.fill" : "mappin.and.ellipse")
                        .imageScale(.small)
                    Text(name ?? anchorLabel)
                        .font(.headline)
                        // One line over the map: a long name wrapped as
                        // "Show all" came, which took 23 points of an iPhone
                        // SE's map at AX1, and the map framed again, counted
                        // none out of view and bounced (QA eighteenth pass).
                        // The label has it whole.
                        .lineLimit(mapShown ? 1 : nil)
                        // A little smaller before it's cut: "Crown Heig…" and
                        // "Hell's Kitch…" on an SE at AX1 (UX twentieth pass).
                        .minimumScaleFactor(mapShown ? 0.85 : 1)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
            }
            .accessibilityLabel("Area: \(anchorLabel)")
            .accessibilityHint("Choose where to look")
            // Voice Control: the short name it may show, too.
            .accessibilityInputLabels(anchorLabel == shortAnchorLabel ? [anchorLabel, "Area"] : [anchorLabel, shortAnchorLabel, "Area"])
            .layoutPriority(form == .words ? 0 : 1)
            Spacer(minLength: 0)
            if showsUpdating, response != nil {
                ProgressView().accessibilityLabel("Updating picks")
            } else if mapShown, mapIsSliver {
                showList.fixedSize()
            } else if mapShown, mapOutOfView > 0 {
                showAll(form).fixedSize()
            } else if mapShown, name == nil, shortAnchorLabel != anchorLabel {
                // Room for "Show all", unseen, so a name with a short form
                // keeps one form as "Show all" comes and goes: "Meatpacking
                // District" turned into "Meatpacking" and back as you swiped
                // (UX twentieth pass).
                Text("Show all")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(minWidth: 44, minHeight: 44)
                    .fixedSize()
                    .hidden()
                    .accessibilityHidden(true)
            }
        }
    }

    /// On a sliver of map, the list, where "Show all" would be: the map has
    /// room for a kilometer around the selected pick and little else, and
    /// nothing pointed to the list (UX nineteenth pass; B-52). The toolbar's
    /// button does the same, as a symbol.
    private var showList: some View {
        Button {
            withAnimation { showingMap = false }
        } label: {
            Text("Show list")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .lineLimit(1)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        // Not the toolbar's "Show list", a few points above it: VoiceOver
        // heard two of them (UX twentieth pass).
        .accessibilityLabel("Show list instead")
        .accessibilityInputLabels(["Show list instead", "Show list"])
        .accessibilityHint("The map is small at this text size")
        // Held, it shows large, as "Show all" does.
        .accessibilityShowsLargeContentViewer {
            Label("Show list", systemImage: "list.bullet")
        }
    }

    private enum ShowAllForm { case label, count, words }

    /// The map's "Show all", at the end of the area row while picks are out
    /// of the map's view: on the map it covered the selected balloon on a
    /// small phone, and without it there a short map's numbers with gaps
    /// read as missing picks (UX seventeenth pass). Here it takes none of
    /// the map's height. Always in words, shorter where the row is tight
    /// (`header`).
    private func showAll(_ form: ShowAllForm) -> some View {
        let count = min(response?.items.count ?? 0, 10)
        return Button {
            showAllRequest += 1
        } label: {
            Group {
                switch form {
                case .label: Label("Show all \(count)", systemImage: "arrow.up.left.and.arrow.down.right")
                case .count: Text("Show all \(count)")
                case .words: Text("Show all")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tint)
            .lineLimit(1)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Show all \(count)")
        // Voice Control: the words it shows, too.
        .accessibilityInputLabels(["Show all", "Show all \(count)"])
        .accessibilityHint(mapOutOfView == 1 ? "Zooms the map out to the one out of view" : "Zooms the map out to the \(mapOutOfView) out of view")
        // Held, it shows large: the text over the map stops growing at AX1.
        .accessibilityShowsLargeContentViewer {
            Label("Show all \(count)", systemImage: "arrow.up.left.and.arrow.down.right")
        }
    }

    /// Where the map waits for its first picks: the area chosen, or where
    /// you are (none until the first fix), or the East Village.
    private var loadingCenter: CLLocationCoordinate2D? {
        if !areaSlug.isEmpty, let area = session.meta?.area(areaSlug) {
            return CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude)
        }
        if let fix = location.lastFix { return fix.coordinate }
        if location.access == .allowed { return nil }
        return fallbackCenter
    }

    private var fallbackCenter: CLLocationCoordinate2D? {
        session.meta?.area(Self.fallbackArea).map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            // The fullest "Show all" that leaves the area's name whole, or
            // else its words alone with the name cut at its end: the name
            // took the row first, and "Show all" was a symbol that read as
            // full screen (UX eighteenth pass).
            ViewThatFits(in: .horizontal) {
                areaRow(.label)
                areaRow(.count)
                areaRow(.words)
                // Over the map, then the name New Yorkers use: "Lower East…"
                // and "Bedford-St…" made you work out where you were from
                // the map (UX nineteenth pass). The list wraps the full one.
                if mapShown, shortAnchorLabel != anchorLabel { areaRow(.words, name: shortAnchorLabel) }
            }

            // Only chips with enough places nearby tonight, so none is a dead end.
            if let vibes = session.meta?.vibes.filter({ $0.key == vibe || availableVibes?.contains($0.key) ?? true }), !vibes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.s) {
                        Chip(title: "Anything", isSelected: vibe == nil) { vibe = nil }
                        ForEach(vibes) { option in
                            Chip(title: option.label, isSelected: vibe == option.key) {
                                vibe = vibe == option.key ? nil : option.key
                            }
                        }
                    }
                    .padding(.horizontal, Space.l)
                }
                .padding(.horizontal, -Space.l)
                .sensoryFeedback(.selection, trigger: vibe)
                .modifier(VibeAdjustable(isOn: voiceOverOn, vibe: $vibe, keys: [nil] + vibes.map(\.key), value: vibes.first(where: { $0.key == vibe })?.label ?? "Anything"))
            }
        }
    }

    private var anchorLabel: String {
        if let slug = usedFallbackArea ? Self.fallbackArea : (areaSlug.isEmpty ? nil : areaSlug),
           let area = session.meta?.area(slug) {
            return area.name
        }
        if let label = response?.anchor.label, !areaSlug.isEmpty { return label }
        return location.isApproximate ? "Near me (approximate)" : "Near me"
    }

    /// The area's short name where it has one ("Bed-Stuy", "LES"), for a
    /// row that can't hold the whole. Near you, "approximate" is left to
    /// the location notice, which says it.
    private var shortAnchorLabel: String {
        if let slug = usedFallbackArea ? Self.fallbackArea : (areaSlug.isEmpty ? nil : areaSlug),
           let area = session.meta?.area(slug) {
            return area.shortName ?? area.name
        }
        if response?.anchor.label != nil, !areaSlug.isEmpty { return anchorLabel }
        return "Near me"
    }

    @ViewBuilder
    private var notices: some View {
        if let locationNote { locationBar(locationNote, overMap: false) }
        // Before the evening, the list is for later tonight: say so, so
        // "Opens at 5pm" doesn't read as a mistake.
        if let notice = response?.notice {
            NoticeBar(systemImage: "clock", text: notice)
        }
        if let error, response != nil {
            NoticeBar(systemImage: "exclamationmark.triangle", text: "Couldn't refresh. \(error.message)", actionTitle: "Retry", actionLabel: "Retry loading picks") {
                Task { await load() }
            }
        }
    }

    /// Why the picks aren't from where you are, when they aren't.
    private enum LocationNote { case ask, off, approximate }

    private var locationNote: LocationNote? {
        guard areaSlug.isEmpty else { return nil }
        switch location.access {
        case .notDetermined where usedFallbackArea: return .ask
        case .denied where usedFallbackArea, .restricted where usedFallbackArea: return .off
        case .allowed where location.isApproximate: return .approximate
        default: return nil
        }
    }

    /// Over the map, one row and the words that fit it. The header names the
    /// area there: "Location isn't on: East Village" read as if the East
    /// Village's location were off (UX sixteenth pass).
    @ViewBuilder
    private func locationBar(_ note: LocationNote, overMap: Bool) -> some View {
        switch note {
        case .ask:
            NoticeBar(systemImage: "location.slash", text: overMap ? "Location isn't on" : "Showing the East Village. Allow location to see places near you.", shortText: "Location isn't on", actionTitle: "Allow", actionLabel: "Allow location", oneRow: overMap) {
                Task { await location.requestAccess() }
            }
        case .off:
            // Settings turns it back on; the area button above already
            // changes the area (UX thirteenth pass). Under parental controls
            // Settings can't, so there it's the area.
            if location.access == .denied {
                NoticeBar(systemImage: "location.slash", text: overMap ? "Location is off" : "Location is off, so these are in the East Village.", shortText: "Location is off", actionTitle: "Settings", actionLabel: "Open Settings to turn on location", oneRow: overMap) {
                    location.openSettings()
                }
            } else {
                NoticeBar(systemImage: "location.slash", text: overMap ? "Location is off" : "Location is off, so these are in the East Village.", shortText: "Location is off", actionTitle: "Change area", oneRow: overMap) {
                    showingAreaPicker = true
                }
            }
        case .approximate:
            NoticeBar(systemImage: "location.circle", text: overMap ? "Your location is approximate" : "Your location is approximate, so distances may be off.", shortText: "Location is approximate", actionTitle: "Pick an area", oneRow: overMap) {
                showingAreaPicker = true
            }
        }
    }

    /// What the list shows above its picks, most urgent first.
    private enum MapBar: Hashable { case refresh, checkIn, plan, location, ahead }

    private var mapBars: [MapBar] {
        var bars: [MapBar] = []
        if error != nil, response != nil { bars.append(.refresh) }
        // By day, "How was it?" first; from the evening, tonight's plan
        // (UX eleventh pass: check-ins stay open into the next night).
        let checkIn: [MapBar] = checkIns.isEmpty ? [] : [.checkIn]
        let plan: [MapBar] = myPlan == nil ? [] : [.plan]
        bars += response?.isEveningAhead == true ? checkIn + plan : plan + checkIn
        if locationNote != nil { bars.append(.location) }
        if response?.notice != nil { bars.append(.ahead) }
        return bars
    }

    /// Over the map, the most urgent one, in a row, so the map keeps its
    /// room on a small phone: a refresh that failed (the pins are the old
    /// ones), "How was it?" and your plan (which first depends on the time of
    /// day), why the picks aren't from where you are, and the evening-ahead
    /// note that explains "Opens at 5pm". The list shows them all.
    @ViewBuilder
    private var mapNotices: some View {
        // Undo takes the bar's place while it shows: one bar over the map.
        // Stacked, the two left an iPhone SE at accessibility sizes no map,
        // which then zoomed out to the continent (UX sixteenth pass). With no
        // bar on top it floats above the cards.
        if hidden != nil, !mapBars.isEmpty {
            undoBar(.mapTop)
        } else {
        ForEach(mapBars.prefix(1), id: \.self) { bar in
            switch bar {
            case .refresh:
                NoticeBar(systemImage: "exclamationmark.triangle", text: "Couldn't refresh. \(error?.message ?? "")", shortText: "Couldn't refresh", actionTitle: "Retry", actionLabel: "Retry loading picks", oneRow: true) {
                    Task { await load() }
                }
            case .checkIn:
                if let checkIn = checkIns.first {
                    // Where the name doesn't fit two lines, the question without it, and
                    // Rate in words: the name and a star read as a favorite, not
                    // "rate last night" (UX sixteenth pass). The sheet names the place.
                    NoticeBar(systemImage: "star.bubble", text: "How was \(checkIn.venue.name) \(checkIn.when)?", place: checkIn.venue.name, shortText: "How was \(checkIn.venue.name)?", fallback: "How was it \(checkIn.when)?", textAction: { openCheckIn(checkIn) }, textRepeatsAction: true, actionTitle: "Rate", actionLabel: "Rate \(checkIn.venue.name)", oneRow: true) {
                        openCheckIn(checkIn)
                    }
                }
            case .plan:
                if let myPlan {
                    // The list's words where they fit (`PlanBanner`).
                    let name = myPlan.venue.name
                    NoticeBar(systemImage: "calendar.badge.checkmark",
                              text: myPlan.isMine ? "Your plan tonight: \(name)" : "You're in with \(myPlan.owner.firstName): \(name)",
                              place: name,
                              shortText: myPlan.isMine ? "Your plan: \(name)" : "In with \(myPlan.owner.firstName): \(name)",
                              textAction: { path.append(myPlan.venue) }, textHint: "Opens the place",
                              actionTitle: "Directions", actionLabel: "Directions to \(name)", actionImage: "arrow.triangle.turn.up.right.diamond.fill", oneRow: true) {
                        EventLogger.shared.directions(venueId: myPlan.venue.id, surface: .map)
                        myPlan.venue.openDirections(from: location.lastFix)
                    }
                }
            case .location:
                if let locationNote { locationBar(locationNote, overMap: true) }
            case .ahead:
                if let notice = response?.notice {
                    Label(notice, systemImage: "clock")
                        .font(.footnote)
                        .foregroundStyle(Color.wtmSecondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        }
    }

    /// Where Undo shows: at the bottom over the list, and over the map in
    /// the place of the bar on top, or above the cards where there's none.
    private enum UndoPlace { case screenBottom, overCards, mapTop }

    /// "Hidden X · Undo", floating above the tab bar: you come back from the
    /// venue page wherever you'd scrolled, so the top of the list may be
    /// off screen. Over the map it floats above the cards, in one row and at
    /// their margins, or takes the place of the bar on top. Gone after 10
    /// seconds (30 with VoiceOver).
    @ViewBuilder
    private func undoBar(_ at: UndoPlace) -> some View {
        if let hidden {
            let text = undoFailed ? "Couldn't bring back \(hidden.venue.name)." : "Hidden \(hidden.venue.name)"
            let floating = at != .mapTop
            // One row over the map, so it doesn't take more of it (D-042).
            NoticeBar(systemImage: undoFailed ? "exclamationmark.triangle" : "eye.slash", text: text, shortText: undoFailed ? "Couldn't bring it back" : "Hidden", actionTitle: undoFailed ? "Try again" : "Undo", actionLabel: undoFailed ? "Try again to bring back \(hidden.venue.name)" : "Undo hiding \(hidden.venue.name)", prominent: true, oneRow: at != .screenBottom) { undoHide(hidden) }
                // An edge, so it reads as floating over the cards in dark mode too.
                .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Color(.separator), lineWidth: floating ? 0.5 : 0))
                .shadow(color: .black.opacity(floating ? 0.15 : 0), radius: 12, y: 4)
                .padding(.horizontal, at == .overCards ? Space.xl : at == .screenBottom ? Space.l : 0)
                .padding(.bottom, floating ? Space.s : 0)
                .transition(at == .screenBottom ? .move(edge: .bottom).combined(with: .opacity) : .opacity)
                .task(id: hidden.venue.id) {
                    let place = switch at {
                    case .screenBottom: "at the bottom of the screen"
                    case .overCards: "just above the cards"
                    case .mapTop: "at the top of the map"
                    }
                    AccessibilityNotification.Announcement(undoFailed ? "\(text) Try again is \(place)." : "\(text). Undo is \(place).").post()
                    // Cancelled means the bar was rebuilt (list to map, say), not
                    // that time ran out: leave it for the new bar's own timer.
                    do { try await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 30 : 10)) } catch { return }
                    if self.hidden?.venue.id == hidden.venue.id { self.hidden = nil }
                }
        }
    }

    /// A place just hidden from this list, with what Undo has to put back.
    private struct HiddenPick {
        let venue: Venue
        let wasSaved: Bool
        /// The list and rank the hide was logged with, so Undo can take it back.
        var requestId: String? = nil
        var position: Int? = nil
        /// The pick as it was, where it was, and the list it was in, so Undo
        /// puts it back in place without reloading the list.
        var pick: Pick? = nil
        var index = 0
        var listId: String? = nil
    }

    private func undoHide(_ pick: HiddenPick) {
        hidden = nil
        Task {
            do {
                try await APIClient.shared.send("DELETE", "venues/\(pick.venue.id)/dismissal", body: ["requestId": pick.requestId, "position": pick.position])
                if pick.wasSaved { try await APIClient.shared.send("PUT", "venues/\(pick.venue.id)/save") }
                undoFailed = false
                session.noteChange()
                // Back where it was, if the list is still the one it left;
                // after a new area or vibe, a fresh list.
                if let restored = pick.pick, let listId = pick.listId, var current = response, current.requestId == listId,
                   !current.items.contains(where: { $0.venue.id == restored.venue.id }) {
                    current.items.insert(restored, at: min(pick.index, current.items.count))
                    response = current
                } else {
                    await load()
                }
            } catch {
                // Back on screen, saying so; trying again is the same tap.
                undoFailed = true
                hidden = pick
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let response {
            if response.anchor.outsideServiceArea == true {
                ContentUnavailableView {
                    Label("WTM is New York only for now", systemImage: "map")
                } description: {
                    Text("You're outside the city. Browse a neighborhood to plan ahead.")
                } actions: {
                    Button("Choose a neighborhood") { showingAreaPicker = true }
                        .buttonStyle(.secondary)
                }
                .padding(.top, Space.xl)
            } else if response.items.isEmpty {
                emptyState
            } else {
                picks(response)
            }
        } else if let error {
            ErrorStateView(error: error) { await load() }
                .padding(.top, Space.xl)
        } else {
            ForEach(0..<3, id: \.self) { _ in
                PickCard.placeholder
            }
        }
    }

    @ViewBuilder
    private func picks(_ response: PicksResponse) -> some View {
        // A list that isn't personal yet says how to make it so, after the
        // first two picks: places first, then how to make them better.
        let needsTaste = response.items.prefix(10).filter({ $0.reasons.contains(where: \.isPersonal) }).count < 3
        let showsWalk = response.anchor.kind == "location"
        ForEach(Array(response.items.enumerated()), id: \.element.id) { index, pick in
            // The first pick leads; the group vote is offered right after it.
            if index == 1 {
                GroupVoteRow { showingGroupVote = true }
            }
            if needsTaste, index == min(2, response.items.count - 1), index > 0 || response.items.count == 1 {
                MakeItYoursCard { showingFavorites = true }
            }
            NavigationLink(value: pick.venue) {
                PickCard(pick: pick, style: index == 0 ? .top : index < 5 ? .standard : .compact, showsWalk: showsWalk)
            }
            .buttonStyle(.plain)
            // VoiceOver saves from the card's actions, one stop per pick, so
            // it doesn't hear the bookmark; Voice Control taps the bookmark
            // by its place's name, and Switch Control reaches it after the card.
            .accessibilityValue(pick.viewer.saved ? "Saved" : "")
            .accessibilityAction(named: pick.viewer.saved ? "Remove from saved" : "Save") {
                toggleSave(pick, surface: .tonight, requestId: response.requestId, position: servedRanks[pick.venue.id] ?? index)
            }
            // Voice Control opens a pick by its name, not the whole card.
            .accessibilityInputLabels([pick.venue.name])
            .accessibilitySortPriority(1)
            .overlay(alignment: .topTrailing) {
                SaveButton(isSaved: pick.viewer.saved, placeName: pick.venue.name) { toggleSave(pick, surface: .tonight, requestId: response.requestId, position: servedRanks[pick.venue.id] ?? index) }
                    .padding(Space.s)
                    .accessibilityHidden(voiceOverOn)
            }
            .accessibilityElement(children: .contain)
            .onAppear {
                EventLogger.shared.impression(venueId: pick.venue.id, surface: .tonight, requestId: response.requestId, position: servedRanks[pick.venue.id] ?? index)
            }
            // The old list stays visible but dimmed while a new vibe or area loads.
            .opacity(showsUpdating ? 0.5 : 1)
            .animation(.easeOut(duration: 0.2), value: showsUpdating)
        }
        if response.items.count == 1 {
            GroupVoteRow { showingGroupVote = true }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let vibe, let label = session.meta?.vibeLabel(vibe) {
            ContentUnavailableView {
                Label("Nothing open for \(label.lowercased()) here \(response?.isEveningAhead == true ? "tonight" : "right now")",
                      systemImage: "moon.zzz")
            } description: {
                Text("Try everything around here, or another neighborhood.")
            } actions: {
                Button("Show everything") { self.vibe = nil }
                    .buttonStyle(.secondary)
            }
            .padding(.top, Space.xl)
        } else {
            ContentUnavailableView {
                Label(response?.isEveningAhead == true ? "Nothing open around here tonight" : "Nothing open around here right now",
                      systemImage: "moon.zzz")
            } description: {
                Text(response?.isEveningAhead == true
                     ? "Places open this evening will show up here. Try another neighborhood."
                     : "Places we know are open will show up here. Try another neighborhood.")
            } actions: {
                Button("Choose a neighborhood") { showingAreaPicker = true }
                    .buttonStyle(.secondary)
            }
            .padding(.top, Space.xl)
        }
    }

    // MARK: - Data

    private func load() async {
        loadsInFlight += 1
        defer { loadsInFlight -= 1 }
        // A load that answers after the area or vibe changed (a refresh, say)
        // mustn't replace the newer list.
        let key = loadKey
        var query: [String: String?] = ["mode": "tonight", "limit": "25", "vibe": vibe]
        var here: CLLocationCoordinate2D?
        if !areaSlug.isEmpty {
            query["area"] = areaSlug
            usedFallbackArea = false
        } else if let fix = await location.currentLocation() {
            here = fix.coordinate
            usedFallbackArea = false
        } else {
            query["area"] = Self.fallbackArea
            usedFallbackArea = true
        }
        do {
            // What this phone kept showing with nothing done, so it rotates out (D-035).
            let result: PicksResponse = try await APIClient.shared.get("recommendations", query: query, near: here, headers: SeenPicks.header())
            guard key == loadKey else { return }
            response = result
            loadedKey = key
            servedRanks = Dictionary(result.items.enumerated().map { ($1.venue.id, $0) }, uniquingKeysWith: { first, _ in first })
            #if DEBUG
            // Hides a pick a moment after the list shows, as a real hide
            // would: the map's selected pick with -wtmMapPick, else the first.
            if DebugLaunch.showsHidden, !debugHid, result.items.indices.contains((DebugLaunch.mapPick ?? 1) - 1) {
                debugHid = true
                let pick = result.items[(DebugLaunch.mapPick ?? 1) - 1]
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    let removed = removePick(pick.venue.id)
                    hidden = HiddenPick(venue: pick.venue, wasSaved: false, pick: removed?.pick, index: removed?.index ?? 0, listId: result.requestId)
                }
            }
            #endif
            // The server counts chips with or without one selected, so they follow
            // the area. An older server sent none with a chip on: keep the last.
            if vibe == nil || result.availableVibes != nil { availableVibes = result.availableVibes }
            loadedAt = Date()
            error = nil
        } catch is CancellationError {
        } catch {
            guard key == loadKey else { return }
            self.error = APIError.from(error)
        }
    }

    private func loadPlan() async {
        myPlan = await PlanActions.current()
    }

    /// Takes a pick out of the list, and says what and where it was.
    @discardableResult
    private func removePick(_ venueId: String) -> (pick: Pick, index: Int)? {
        guard var current = response, let index = current.items.firstIndex(where: { $0.venue.id == venueId }) else { return nil }
        let pick = current.items.remove(at: index)
        response = current
        return (pick, index)
    }

    private func loadCheckIns() async {
        if let result: CheckInsResponse = try? await APIClient.shared.get("check-ins") {
            checkIns = result.checkIns.filter { !SkippedCheckIns.contains($0) }
        }
    }

    /// A check-in in the sheet over the map, and where its rating counts.
    private struct OpenCheckIn: Identifiable {
        let checkIn: CheckIn
        let surface: String
        var id: String { checkIn.id }
    }

    /// The surface goes in the sheet's item: the sheet builds its content
    /// from the view as last drawn, and the map draws nothing that reads
    /// `remindedVenueId`, so a reminder tap made just before was missed (B-51).
    private func openCheckIn(_ checkIn: CheckIn) {
        ratingCheckIn = OpenCheckIn(checkIn: checkIn, surface: checkIn.venue.id == remindedVenueId ? "reminder" : "map")
    }

    private func update(venueId: String, _ change: (inout Pick) -> Void) {
        guard var current = response, let index = current.items.firstIndex(where: { $0.venue.id == venueId }) else { return }
        change(&current.items[index])
        response = current
    }

    private func toggleSave(_ pick: Pick, surface: EventLogger.Surface, requestId: String?, position: Int) {
        let saving = !pick.viewer.saved
        update(venueId: pick.venue.id) { $0.viewer.saved = saving }
        if saving { SeenPicks.acted(on: pick.venue.id) }
        Task {
            do {
                try await APIClient.shared.send(saving ? "PUT" : "DELETE", "venues/\(pick.venue.id)/save", body: ["surface": surface.rawValue, "requestId": requestId, "position": position])
                session.noteChange()
            } catch {
                update(venueId: pick.venue.id) { $0.viewer.saved = !saving }
            }
        }
    }
}

/// The map while its first picks load: where they'll be, and a spinner. It
/// moves to where you are when the first fix comes after it appears.
private struct MapLoading: View {
    let center: CLLocationCoordinate2D?
    /// Until your location's first fix, not a blank grid (QA twelfth pass).
    let fallback: CLLocationCoordinate2D?
    let showsUser: Bool
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position) {
            if showsUser { UserAnnotation() }
        }
        .onChange(of: center.map { "\($0.latitude),\($0.longitude)" }, initial: true) {
            if let center {
                position = .region(MKCoordinateRegion(center: center, latitudinalMeters: 2000, longitudinalMeters: 2000))
            } else if showsUser {
                position = .userLocation(fallback: fallback.map { .region(MKCoordinateRegion(center: $0, latitudinalMeters: 2000, longitudinalMeters: 2000)) } ?? .automatic)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        // Where "Show all" goes, so it doesn't cover your location.
        .overlay(alignment: .top) {
            HStack(spacing: Space.s) {
                ProgressView()
                Text("Finding picks")
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            // Not a capsule: those are for tapping (UX thirteenth pass).
            .background(.regularMaterial, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .padding(.top, Space.s)
            // Over a map, text stops growing where the map's other text does (D-033).
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The way into a group vote, always one tap away under the filters.
private struct GroupVoteRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                // The text needs the width at accessibility sizes.
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "person.3.fill")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    // Short at accessibility sizes, so it doesn't push the picks off screen.
                    Text(typeSize.isAccessibilitySize ? "Start a group vote" : "Deciding with friends?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                    if !typeSize.isAccessibilitySize {
                        Text("Start a group vote. They vote from a link, no app needed.")
                            .font(.footnote)
                            .foregroundStyle(Color.wtmSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Space.s)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(Space.m)
            .background(Color.wtmCard, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// For a list that isn't personal yet (a new account): one action that fixes it.
private struct MakeItYoursCard: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Make these picks yours")
                    .font(.headline)
                Text("Heart a few places you love and WTM learns your taste. Friends make it even better.")
                    .font(.subheadline)
                    .foregroundStyle(Color.wtmSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: action) {
                Label("Add places you love", systemImage: "heart")
            }
            .buttonStyle(.secondary)
        }
        .cardBackground()
    }
}

/// Your plan for tonight, pinned above the picks with directions one tap away.
private struct PlanBanner: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(LocationService.self) private var location
    let plan: Plan
    let open: () -> Void

    private var caption: String {
        plan.isMine ? "Your plan tonight" : "You're in with \(plan.owner.firstName)"
    }

    private var detail: String? {
        if plan.isMine {
            let names = plan.joined.map(\.firstName)
            if !names.isEmpty { return "With \(Format.names(names))" }
            return plan.otherJoinCount > 0 ? "\(plan.otherJoinCount) going with you" : "Friends can see it and join"
        }
        return nil
    }

    var body: some View {
        // Side by side; stacked at accessibility sizes so nothing wraps mid-word.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m)) : AnyLayout(HStackLayout(spacing: Space.m))
        layout {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(caption)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(plan.venue.name)
                        .font(.venueName(.title3))
                        .foregroundStyle(Color.primary)
                    HoursText(hours: plan.hours)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Color.wtmSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the place")

            Button {
                EventLogger.shared.directions(venueId: plan.venue.id, surface: .tonight)
                plan.venue.openDirections(from: location.lastFix)
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
            }
            .buttonStyle(SecondaryButtonStyle(fullWidth: typeSize.isAccessibilitySize))
            .accessibilityLabel("Directions to \(plan.venue.name)")
            .accessibilityInputLabels(["Directions"])
        }
        .cardBackground()
    }
}

// MARK: - Vibe for VoiceOver

/// For VoiceOver, the vibe chips are one adjustable "Vibe" stop, so the picks
/// aren't fourteen swipes away. Voice Control and Switch Control keep the
/// chips, which they reach by name or by scanning.
private struct VibeAdjustable: ViewModifier {
    let isOn: Bool
    @Binding var vibe: String?
    let keys: [String?]
    let value: String

    func body(content: Content) -> some View {
        if isOn {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Vibe")
                .accessibilityValue(value)
                .accessibilityAdjustableAction { direction in
                    guard let index = keys.firstIndex(of: vibe) else { return }
                    switch direction {
                    case .increment: if index + 1 < keys.count { vibe = keys[index + 1] }
                    case .decrement: if index > 0 { vibe = keys[index - 1] }
                    @unknown default: break
                    }
                }
                // Without its own, a double-tap would land on whichever chip
                // is under the row's middle. It does nothing, so it isn't
                // read as a button.
                .accessibilityAction {}
                .accessibilityRemoveTraits(.isButton)
        } else {
            content
        }
    }
}

#Preview {
    TonightView()
        .environment(Session())
        .environment(LocationService())
}
