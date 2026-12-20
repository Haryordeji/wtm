//
//  VenueDetailView.swift
//  WhatsTheMove
//
//  One place: why it's a pick for you, which friends know it, what people say,
//  hours, and what to do next. "I'm going tonight" is the primary action: it
//  makes a plan friends can see and join.
//

import SwiftUI
import MapKit

struct VenueDetailView: View {
    let venueId: String
    var surface: EventLogger.Surface = .venue
    var requestId: String?
    /// The place's rank in that list, sent with what you do here so the
    /// server needn't keep which places a list held (D-031).
    var position: Int?
    /// What the list already knew, shown at once while the rest loads.
    var preview: Venue?
    /// Lets the list that opened this keep its card in sync.
    var onViewerChange: ((ViewerState) -> Void)?
    /// Called after "Don't show me this" with whether it was saved, so the
    /// list can drop the card and offer an undo that restores everything.
    /// After a hide, with the list and rank it was logged with, for Undo.
    var onHide: ((_ venue: Venue, _ wasSaved: Bool, _ requestId: String?, _ position: Int?) -> Void)?

    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var detail: VenueDetail?
    @State private var error: APIError?
    @State private var showingRate = false
    @State private var showingReport = false
    @State private var showingDismiss = false
    @State private var showingHours = false
    @State private var planWorking = false
    @State private var actionError: String?
    /// Your other commitment tonight, while we ask whether to switch.
    @State private var pendingSwitch: Plan?
    /// Cancelling a plan friends joined asks first: they'll see it's off.
    @State private var pendingCancel: Plan?
    /// Your plan here, for who has joined it.
    @State private var myPlan: Plan?
    /// Hiding a saved place asks first: it also leaves your saved places.
    @State private var pendingHide: DismissReason?
    @State private var reminderOffer: ReminderOffer?
    /// The big name has scrolled under the bar: show it there instead.
    @State private var titleInBar = false
    /// Where the big name ends, in the scroll content.
    @State private var nameBottom: CGFloat = .infinity

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else if let preview {
                loadingPreview(preview)
            } else {
                LoadingView(label: "Loading place")
            }
        }
        .background(Color.wtmPage)
        // Also the screen's name to VoiceOver and in the back button's menu.
        .navigationTitle(detail?.venue.name ?? preview?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task {
            await load()
            #if DEBUG
            showingRate = DebugLaunch.sheet == "rate"
            showingReport = DebugLaunch.sheet == "report"
            #endif
        }
        .sheet(isPresented: $showingRate) {
            if let detail {
                RateSheet(venue: detail.venue, current: detail.viewer.rating, currentTags: detail.viewer.tags ?? []) { rating, tags in
                    var viewer = detail.viewer
                    viewer.rating = rating
                    viewer.tags = tags
                    if rating != nil { viewer.saved = false }
                    apply(viewer)
                }
            }
        }
        .sheet(isPresented: $showingReport) {
            if let detail { ReportSheet(venue: detail.venue) }
        }
        .confirmationDialog(
            "Switch your plan?",
            isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } }),
            titleVisibility: .visible,
            presenting: pendingSwitch
        ) { old in
            Button("Switch to \(detail?.venue.name ?? "this place")") {
                if let detail { Task { await commitPlan(detail, replacing: old) } }
            }
            Button("Keep \(old.venue.name)", role: .cancel) {}
        } message: { old in
            Text(PlanActions.switchMessage(from: old))
        }
        .confirmationDialog(
            "Cancel your plan?",
            isPresented: Binding(get: { pendingCancel != nil }, set: { if !$0 { pendingCancel = nil } }),
            titleVisibility: .visible,
            presenting: pendingCancel
        ) { plan in
            Button("Cancel plan", role: .destructive) { if let detail { cancelPlan(detail) } }
            Button("Keep plan", role: .cancel) {}
        } message: { plan in
            Text(Self.joinersLine(plan))
        }
        .confirmationDialog(
            "Hide \(detail?.venue.name ?? "this place")?",
            isPresented: Binding(get: { pendingHide != nil }, set: { if !$0 { pendingHide = nil } }),
            titleVisibility: .visible,
            presenting: pendingHide
        ) { reason in
            Button("Hide it", role: .destructive) { if let detail { dismissVenue(detail, reason: reason) } }
            Button("Keep it", role: .cancel) {}
        } message: { _ in
            Text("It's in your saved places. Hiding it takes it out of them too.")
        }
        .reminderOffer($reminderOffer)
    }

    /// "Maya joined it and will see it's off."
    private static func joinersLine(_ plan: Plan) -> String {
        var names = plan.joined.map(\.firstName)
        if plan.otherJoinCount > 0 { names.append("\(plan.otherJoinCount) more") }
        return "\(Format.names(names)) joined it and will see it's off."
    }

    /// The name and basics from the list, so opening a place never shows a blank screen.
    private func loadingPreview(_ venue: Venue) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                MapHeader(venue: venue)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(venue.name)
                        .font(.system(.largeTitle, design: .serif).weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(venue.kindAndPlace)
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                }
                ProgressView().frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Space.l)
        }
    }

    // MARK: - Content

    private func content(_ detail: VenueDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                MapHeader(venue: detail.venue)

                VStack(alignment: .leading, spacing: Space.s) {
                    Text(detail.venue.name)
                        .font(.system(.largeTitle, design: .serif).weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.contentSpace)).maxY } action: { nameBottom = $0 }
                    metaLine(detail)
                        .font(.subheadline)
                    HoursText(hours: detail.hours)
                }

                actions(detail)

                // "You're going tonight" is already the plan block above.
                let reasons = detail.reasons.filter { $0.kind != "own_planned" }
                if !reasons.isEmpty {
                    section("Why it's a pick") {
                        VStack(alignment: .leading, spacing: Space.m) {
                            ForEach(reasons, id: \.self) { ReasonRow(reason: $0) }
                        }
                    }
                }

                if !detail.social.people.isEmpty || detail.social.circleCount != nil {
                    section("Friends") { FriendsAtVenue(social: detail.social) }
                }

                if !detail.tags.isEmpty {
                    // Plain text, not capsules: capsules in this app are things you tap.
                    section("What people say") {
                        VStack(alignment: .leading, spacing: Space.s) {
                            ForEach(detail.tags) { tag in
                                HStack {
                                    Text(tag.label)
                                    Spacer()
                                    Text("\(tag.count) \(tag.count == 1 ? "person" : "people")")
                                        .foregroundStyle(Color.wtmSecondary)
                                }
                                .font(.subheadline)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .cardBackground()
                    }
                }

                section("Hours") { hours(detail) }
                info(detail)

                Link(destination: AppConfig.attributionURL) {
                    Text(detail.attribution)
                        .font(.footnote)
                        .foregroundStyle(Color.wtmSecondary)
                }
                .padding(.top, Space.s)
            }
            .padding(.horizontal, Space.l)
            .padding(.bottom, Space.xxl)
            .coordinateSpace(.named(Self.contentSpace))
        }
        .defaultScrollAnchor(Self.startAnchor)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > nameBottom
        } action: { _, passed in
            titleInBar = passed
        }
        .refreshable { await load() }
    }

    private static let contentSpace = "venueContent"

    /// The top, except for screenshots of the page scrolled (`-wtmScrolled`).
    private static var startAnchor: UnitPoint? {
        #if DEBUG
        return DebugLaunch.scrolledToEnd ? .bottom : nil
        #else
        return nil
        #endif
    }

    /// "Wine bar · East Village · 6 min walk", the walk at full strength as on
    /// the pick cards.
    private func metaLine(_ detail: VenueDetail) -> Text {
        let place = detail.venue.kindAndPlace
        let base = Text(place).foregroundStyle(Color.wtmSecondary)
        guard let walk = Format.howFar(walk: detail.walkMinutes, meters: detail.distanceMeters) else { return base }
        let walkText = Text(walk).foregroundStyle(.primary)
        return place.isEmpty ? walkText : base + Text(" · ").foregroundStyle(Color.wtmSecondary) + walkText
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    // MARK: - Actions

    private func actions(_ detail: VenueDetail) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if detail.viewer.dismissed == true {
                // Opened again from search, a friend or a list: say so, and undo.
                NoticeBar(systemImage: "eye.slash", text: "Hidden from your picks", actionTitle: "Show again") { showAgain(detail) }
            }
            if detail.viewer.planned {
                VStack(alignment: .leading, spacing: Space.s) {
                    Label(goingLine, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.tint)
                    Button("Directions") { openDirections(detail.venue) }
                        .buttonStyle(.primary)
                    Button("Cancel plan", role: .destructive) { askToCancel(detail) }
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmError)
                        .frame(minHeight: 44)
                        .disabled(planWorking)
                }
            } else if detail.openTonight == false {
                // Don't offer a plan for a place that won't be open tonight.
                // The hours line above and the week below say when it is open.
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label("Closed tonight", systemImage: "moon.zzz")
                        .font(.headline)
                    Text("Save it for another night.")
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                if closesBeforeArrival(detail) {
                    Label("Closes before you'd get there", systemImage: "clock.badge.exclamationmark")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.wtmSoon)
                }
                ProgressButton(title: "I'm going tonight", isWorking: planWorking) { makePlan(detail) }
            }

            // Tiles side by side; full-width rows at accessibility text sizes.
            let tiles = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
            tiles {
                ActionTile(title: detail.viewer.saved ? "Saved" : "Save", systemImage: detail.viewer.saved ? "bookmark.fill" : "bookmark", isOn: detail.viewer.saved) {
                    toggleSave(detail)
                }
                ActionTile(title: detail.viewer.rating?.title ?? "Been", systemImage: detail.viewer.rating?.symbol ?? "checkmark.circle", isOn: detail.viewer.rating != nil) {
                    showingRate = true
                }
                // It opens the rating, so it isn't read as a switch. The
                // label starts with what the tile says, for Voice Control.
                .accessibilityLabel(detail.viewer.rating.map { "\($0.title), your rating" } ?? "Been here? Rate it")
                .accessibilityHint(detail.viewer.rating == nil ? "" : "Changes or removes your rating")
                .accessibilityInputLabels([detail.viewer.rating?.title ?? "Been", "Rate it"])
                .accessibilityRemoveTraits(.isSelected)
                if !detail.viewer.planned {
                    ActionTile(title: "Directions", systemImage: "arrow.triangle.turn.up.right.diamond", isOn: false) {
                        openDirections(detail.venue)
                    }
                }
            }

            if let actionError {
                Text(actionError).font(.footnote).foregroundStyle(Color.wtmError)
            }
        }
        .sensoryFeedback(.success, trigger: detail.viewer.planned) { _, planned in planned }
    }

    /// Closing soon, and sooner than the walk there plus a little time inside.
    private func closesBeforeArrival(_ detail: VenueDetail) -> Bool {
        guard detail.hours.state == .closingSoon, let left = detail.hours.minutesUntilChange, let walk = detail.walkMinutes else { return false }
        return left < walk + 15
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let detail {
            // Empty until the big name scrolls away, then the name.
            ToolbarItem(placement: .principal) {
                Text(detail.venue.name)
                    .font(Font.venueName(.headline))
                    .lineLimit(1)
                    .opacity(titleInBar ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: titleInBar)
                    .accessibilityHidden(!titleInBar)
            }
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: Self.mapsURL(for: detail.venue), subject: Text(detail.venue.name), message: Text("\(detail.venue.name), \(detail.venue.kindAndPlace)")) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .simultaneousGesture(TapGesture().onEnded { EventLogger.shared.share(venueId: detail.venue.id, surface: surface) })
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Menu {
                        ForEach(DismissReason.allCases) { reason in
                            Button(reason.title) {
                                if detail.viewer.saved { pendingHide = reason } else { dismissVenue(detail, reason: reason) }
                            }
                        }
                    } label: {
                        Label("Don't show me this", systemImage: "eye.slash")
                    }
                    Button { showingReport = true } label: {
                        Label("Report a problem", systemImage: "exclamationmark.bubble")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    // MARK: - Hours and info

    @ViewBuilder
    private func hours(_ detail: VenueDetail) -> some View {
        if let schedule = detail.schedule, !schedule.isEmpty {
            let today = Self.todayKey
            VStack(spacing: Space.s) {
                ForEach(schedule, id: \.day) { day in
                    HStack {
                        Text(day.day).frame(width: 48, alignment: .leading)
                        Text(day.text).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.subheadline.weight(day.day == today ? .semibold : .regular))
                    .foregroundStyle(day.day == today ? .primary : .secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.day == today ? "Today, \(day.day), \(day.text)" : "\(day.day), \(day.text)")
                }
            }
            .cardBackground()
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("We don't know this place's hours, so we never say it's open.")
                    .font(.subheadline)
                    .foregroundStyle(Color.wtmSecondary)
                Button("I know the hours") { showingReport = true }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .cardBackground()
        }
    }

    @ViewBuilder
    private func info(_ detail: VenueDetail) -> some View {
        let venue = detail.venue
        if venue.address != nil || venue.website != nil || venue.phone != nil {
            VStack(alignment: .leading, spacing: 0) {
                if let address = venue.address {
                    infoRow("Address", value: [address, venue.neighborhood].compactMap { $0 }.joined(separator: ", "), systemImage: "mappin") {
                        openDirections(venue)
                    }
                }
                if let website = venue.website, let url = URL(string: website) {
                    Divider()
                    infoRow("Website", value: url.host() ?? website, systemImage: "safari") {
                        UIApplication.shared.open(url)
                    }
                }
                if let phone = venue.phone, let url = URL(string: "tel:\(phone.filter { $0.isNumber || $0 == "+" })") {
                    Divider()
                    infoRow("Phone", value: phone, systemImage: "phone") {
                        UIApplication.shared.open(url)
                    }
                }
            }
            .padding(.horizontal, Space.l)
            .background(Color.wtmCard, in: .rect(cornerRadius: Radius.card, style: .continuous))
        }
    }

    private func infoRow(_ title: String, value: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(Color.wtmSecondary)
                    Text(value).font(.subheadline).foregroundStyle(.tint).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: systemImage).foregroundStyle(.tint).accessibilityHidden(true)
            }
            .padding(.vertical, Space.m)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Data

    private func load() async {
        do {
            let here = await location.currentLocation(maxAge: 600)?.coordinate
            // surface and requestId tie this open to the list it came from (quality report).
            detail = try await APIClient.shared.get("venues/\(venueId)", query: ["surface": surface.rawValue, "requestId": requestId, "position": position.map(String.init)], near: here)
            error = nil
            // Opened: not a pick being skipped any more (D-035).
            SeenPicks.acted(on: venueId)
            myPlan = detail?.viewer.planned == true ? await PlanActions.current() : nil
        } catch is CancellationError {
        } catch {
            self.error = APIError.from(error)
        }
    }

    private func apply(_ viewer: ViewerState) {
        detail?.viewer = viewer
        onViewerChange?(viewer)
        session.noteChange()
    }

    private func toggleSave(_ detail: VenueDetail) {
        let saving = !detail.viewer.saved
        var viewer = detail.viewer
        viewer.saved = saving
        apply(viewer)
        Task {
            do {
                try await APIClient.shared.send(saving ? "PUT" : "DELETE", "venues/\(venueId)/save", body: ["surface": surface.rawValue, "requestId": requestId, "position": position])
            } catch {
                var reverted = viewer
                reverted.saved = !saving
                apply(reverted)
                actionError = APIError.from(error).message
            }
        }
    }

    /// One commitment per night: if you're already going somewhere else, ask first.
    private func makePlan(_ detail: VenueDetail) {
        planWorking = true
        actionError = nil
        Task {
            if let current = await PlanActions.current(), current.venue.id != venueId {
                planWorking = false
                pendingSwitch = current
            } else {
                await commitPlan(detail, replacing: nil)
            }
        }
    }

    private func commitPlan(_ detail: VenueDetail, replacing old: Plan?) async {
        planWorking = true
        defer { planWorking = false }
        do {
            // The server releases whatever you had in the same step (D-026).
            let response: PlanResponse = try await APIClient.shared.send("POST", "plans", body: ["venueId": venueId, "surface": surface.rawValue, "requestId": requestId, "position": position])
            PlanActions.replaced(old)
            var viewer = detail.viewer
            viewer.planned = true
            viewer.planId = response.plan.id
            apply(viewer)
            session.noteChange()
            reminderOffer = await CheckInReminder.scheduleOrOffer(venueId: venueId, venueName: detail.venue.name)
        } catch {
            actionError = APIError.from(error).message
        }
    }

    /// "You're going tonight with Maya." once friends join; until then, that they can.
    private var goingLine: String {
        let alone = "You're going tonight. Friends can see it and join."
        guard let plan = myPlan, plan.isMine, plan.venue.id == venueId else { return alone }
        var names = plan.joined.map(\.firstName)
        let more = plan.otherJoinCount
        if more > 0 { names.append(names.isEmpty ? "\(more) \(more == 1 ? "other" : "others")" : "\(more) more") }
        return names.isEmpty ? alone : "You're going tonight with \(Format.names(names))."
    }

    private func askToCancel(_ detail: VenueDetail) {
        planWorking = true
        Task {
            let plan = await PlanActions.current()
            planWorking = false
            if let plan, plan.isMine, !plan.joined.isEmpty || plan.otherJoinCount > 0 {
                pendingCancel = plan
            } else {
                cancelPlan(detail)
            }
        }
    }

    private func cancelPlan(_ detail: VenueDetail) {
        guard let planId = detail.viewer.planId else { return }
        planWorking = true
        Task {
            defer { planWorking = false }
            do {
                try await APIClient.shared.send("DELETE", "plans/\(planId)")
                var viewer = detail.viewer
                viewer.planned = false
                viewer.planId = nil
                apply(viewer)
                CheckInReminder.cancel(venueId: venueId)
                session.noteChange()
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    private func dismissVenue(_ detail: VenueDetail, reason: DismissReason) {
        let wasSaved = detail.viewer.saved
        // The list may reload meanwhile: Undo needs these, as logged.
        let requestId = requestId, position = position
        Task {
            do {
                try await APIClient.shared.send("PUT", "venues/\(venueId)/dismissal", body: ["reason": reason.rawValue, "surface": surface.rawValue, "requestId": requestId, "position": position])
                var viewer = detail.viewer
                viewer.dismissed = true
                viewer.saved = false
                apply(viewer)
                actionError = nil
                // Visible result: back to the list, without this place (the
                // list offers Undo). Elsewhere, the page says it's hidden.
                if let onHide {
                    onHide(detail.venue, wasSaved, requestId, position)
                    dismiss()
                }
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    private func showAgain(_ detail: VenueDetail) {
        Task {
            do {
                try await APIClient.shared.send("DELETE", "venues/\(venueId)/dismissal")
                var viewer = detail.viewer
                viewer.dismissed = false
                apply(viewer)
                actionError = nil
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    private func openDirections(_ venue: Venue) {
        EventLogger.shared.directions(venueId: venue.id, surface: surface)
        venue.openDirections(from: location.lastFix, walkMinutes: detail?.walkMinutes, distanceMeters: detail?.distanceMeters)
    }

    static func mapsURL(for venue: Venue) -> URL {
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [
            URLQueryItem(name: "q", value: venue.name),
            URLQueryItem(name: "ll", value: "\(venue.latitude),\(venue.longitude)"),
        ]
        return components.url!
    }

    /// "Mon".."Sun" for today in New York, matching the API's schedule.
    private static var todayKey: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let weekday = calendar.component(.weekday, from: .now) // 1 = Sunday
        return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][weekday - 1]
    }
}

// MARK: - Pieces

/// Where it is, at a glance. A tap opens the place in Apple Maps.
private struct MapHeader: View {
    let venue: Venue

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: venue.coordinate, latitudinalMeters: 500, longitudinalMeters: 500)), interactionModes: []) {
            Marker(venue.name, coordinate: venue.coordinate)
                .tint(Color.wtmFill)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 180)
        .overlay(alignment: .bottomTrailing) {
            Label("Maps", systemImage: "arrow.up.right")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, Space.s)
                .padding(.vertical, Space.xs)
                .background(.regularMaterial, in: Capsule())
                .padding(Space.s)
                // Over a fixed-height map: it stops growing (D-033).
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .onTapGesture { venue.openInMaps() }
        .padding(.top, Space.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open \(venue.name) in Maps")
        // What it says on it, for Voice Control.
        .accessibilityInputLabels(["Maps", "Open in Maps"])
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { venue.openInMaps() }
    }
}

private struct ActionTile: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var iconHeight: CGFloat = 28
    let title: String
    let systemImage: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // A row at accessibility sizes, so the label never truncates.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: Space.m)) : AnyLayout(VStackLayout(spacing: Space.xs))
            layout {
                Image(systemName: systemImage)
                    .font(.title3)
                    .frame(height: iconHeight)
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, Space.m)
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color.wtmCard, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.impact(weight: .light), trigger: isOn)
    }
}

/// Who among your friends knows this place, and how.
private struct FriendsAtVenue: View {
    let social: VenueSocial

    private var rows: [(person: PersonRef, status: String)] {
        var seen = Set<String>()
        var result: [(PersonRef, String)] = []
        for (people, status) in [(social.going, "Going tonight"), (social.loved, "Loved it"), (social.liked, "Liked it"), (social.saved, "Wants to go")] {
            for person in people where seen.insert(person.id).inserted {
                result.append((person, status))
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.person.id) { index, row in
                if index > 0 { Divider().padding(.leading, 44) }
                NavigationLink {
                    PersonView(userId: row.person.id, name: row.person.firstName)
                } label: {
                    HStack(spacing: Space.m) {
                        Avatar(name: row.person.firstName, size: 32)
                        Text(row.person.firstName).font(.body).foregroundStyle(.primary)
                        Spacer()
                        Text(row.status).font(.subheadline).foregroundStyle(Color.wtmSecondary)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color(.tertiaryLabel))
                    }
                    .padding(.vertical, Space.s)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(row.person.firstName), \(row.status)")
            }
            if let count = social.circleCount {
                if !rows.isEmpty { Divider().padding(.leading, 44) }
                HStack(spacing: Space.m) {
                    Image(systemName: "person.3.fill")
                        .foregroundStyle(.tint)
                        .frame(width: 32)
                    Text("\(count) \(count == 1 ? "friend of a friend likes" : "friends of friends like") it")
                        .font(.subheadline)
                }
                .padding(.vertical, Space.s)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.xs)
        .background(Color.wtmCard, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }
}
