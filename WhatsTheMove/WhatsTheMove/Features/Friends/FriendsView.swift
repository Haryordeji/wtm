//
//  FriendsView.swift
//  WhatsTheMove
//
//  "What's happening in my circle?" Tonight's plans (join with one tap), open
//  group votes, and the places your friends love, ranked for you. Not a feed:
//  a feed is empty until everyone posts, this is useful with two friends.
//

import SwiftUI

struct FriendsView: View {
    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location

    @State private var home: FriendsHome?
    @State private var error: APIError?
    @State private var showingAddFriends = false
    @State private var showingGroupVote = false
    @State private var joining: String?
    @State private var debugPickId: String?
    @State private var path = NavigationPath()
    /// "I'm in" while you're committed elsewhere tonight: ask before switching.
    @State private var pendingJoin: PendingJoin?
    /// Leaving a friend's plan asks first: one tap shouldn't undo "I'm in".
    @State private var pendingLeave: Plan?
    @State private var reminderOffer: ReminderOffer?
    @State private var actionError: String?

    private struct PendingJoin: Identifiable {
        let plan: Plan
        let current: Plan
        var id: String { plan.id }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let home {
                    if home.friendCount == 0 && home.picks.isEmpty && home.incomingRequestCount == 0 {
                        noFriends
                    } else {
                        content(home)
                    }
                } else if let error {
                    ErrorStateView(error: error) { await load() }
                } else {
                    LoadingView(label: "Loading friends")
                }
            }
            .background(Color.wtmPage)
            .navigationTitle("Friends")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddFriends = true
                    } label: {
                        Label("Add friends", systemImage: "person.badge.plus")
                    }
                }
            }
            .task(id: session.changeCounter) { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $showingAddFriends, onDismiss: { Task { await load() } }) {
                AddFriendsView()
            }
            .sheet(isPresented: $showingGroupVote, onDismiss: { Task { await load() } }) {
                NewGroupVoteView()
            }
            .confirmationDialog(
                "Switch your plan?",
                isPresented: Binding(get: { pendingJoin != nil }, set: { if !$0 { pendingJoin = nil } }),
                titleVisibility: .visible,
                presenting: pendingJoin
            ) { pending in
                Button("Join \(pending.plan.owner.firstName) at \(pending.plan.venue.name)") {
                    Task { await join(pending.plan, replacing: pending.current) }
                }
                Button("Keep \(pending.current.venue.name)", role: .cancel) {}
            } message: { pending in
                Text(PlanActions.switchMessage(from: pending.current))
            }
            .confirmationDialog(
                pendingLeave.map { "Leave \($0.owner.firstName)'s plan?" } ?? "",
                isPresented: Binding(get: { pendingLeave != nil }, set: { if !$0 { pendingLeave = nil } }),
                titleVisibility: .visible,
                presenting: pendingLeave
            ) { plan in
                Button("Leave plan", role: .destructive) { leave(plan) }
                Button("Stay in", role: .cancel) {}
            } message: { plan in
                Text("\(plan.owner.firstName) will see you're not coming to \(plan.venue.name).")
            }
            .alert("Couldn't update the plan", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(actionError ?? "")
            }
            .reminderOffer($reminderOffer)
            .navigationDestination(for: Venue.self) { venue in
                VenueDetailView(venueId: venue.id, surface: .friends, preview: venue)
            }
            .navigationDestination(item: $debugPickId) { id in
                GroupVoteView(pickId: id)
            }
            #if DEBUG
            .onAppear { debugPickId = DebugLaunch.pickId }
            #endif
        }
    }

    // MARK: - States

    private var noFriends: some View {
        ContentUnavailableView {
            Label("Better with friends", systemImage: "person.2")
        } description: {
            Text("See where friends are going tonight, join their plans, and get picks shaped by the places they love.")
        } actions: {
            Button("Find friends") { showingAddFriends = true }
                .buttonStyle(.primaryCompact)
            Button("Start a group vote") { showingGroupVote = true }
                .buttonStyle(.secondary)
        }
    }

    private func content(_ home: FriendsHome) -> some View {
        List {
            if home.incomingRequestCount > 0 || home.friendCount > 0 {
                Section {
                    if home.incomingRequestCount > 0 {
                        NavigationLink {
                            FriendRequestsView()
                        } label: {
                            Label {
                                Text(home.incomingRequestCount == 1 ? "1 friend request" : "\(home.incomingRequestCount) friend requests")
                            } icon: {
                                Image(systemName: "person.crop.circle.badge.plus").foregroundStyle(.tint)
                            }
                        }
                    }
                    if home.friendCount > 0 {
                        NavigationLink {
                            FriendListView()
                        } label: {
                            Label(home.friendCount == 1 ? "1 friend" : "\(home.friendCount) friends", systemImage: "person.2")
                        }
                    }
                }
            }

            Section {
                if home.plans.isEmpty {
                    Text("No plans yet tonight. Open any place and tap \u{201C}I'm going tonight\u{201D} to let friends know.")
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                } else {
                    ForEach(home.plans) { plan in
                        PlanRow(plan: plan, isWorking: joining == plan.id, open: { path.append(plan.venue) }) { toggleJoin(plan) }
                    }
                }
            } header: {
                Text("Tonight")
            }

            Section {
                // Tonight's votes: still voting, decided, or called off.
                ForEach(home.picks) { pick in
                    NavigationLink {
                        GroupVoteView(pickId: pick.id, initial: pick)
                    } label: {
                        GroupVoteRow(pick: pick)
                    }
                }
                Button {
                    showingGroupVote = true
                } label: {
                    Label("Start a group vote", systemImage: "plus.circle")
                }
            } header: {
                Text("Group votes")
            }

            if !home.favorites.isEmpty {
                Section {
                    ForEach(home.favorites) { pick in
                        NavigationLink(value: pick.venue) {
                            FavoriteRow(pick: pick)
                        }
                    }
                } header: {
                    Text("Your friends love")
                } footer: {
                    Text("Places your friends loved or want to go that you haven't been to.")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - Data

    private func load() async {
        do {
            let here = await location.currentLocation(maxAge: 600)?.coordinate
            home = try await APIClient.shared.get("circle", near: here)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = APIError.from(error)
        }
    }

    private func toggleJoin(_ plan: Plan) {
        if plan.viewerJoined {
            pendingLeave = plan
            return
        }
        joining = plan.id
        Task {
            // One commitment per night: ask before leaving another plan.
            if let current = await PlanActions.current(), current.id != plan.id, current.venue.id != plan.venue.id {
                joining = nil
                pendingJoin = PendingJoin(plan: plan, current: current)
            } else {
                await join(plan, replacing: nil)
            }
        }
    }

    private func leave(_ plan: Plan) {
        joining = plan.id
        Task {
            defer { joining = nil }
            do {
                try await PlanActions.release(plan)
                session.noteChange()
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    private func join(_ plan: Plan, replacing old: Plan?) async {
        joining = plan.id
        defer { joining = nil }
        do {
            // The server swaps your commitment in one step (D-026).
            try await APIClient.shared.send("POST", "plans/\(plan.id)/join")
            PlanActions.replaced(old)
            session.noteChange()
            reminderOffer = await CheckInReminder.scheduleOrOffer(venueId: plan.venue.id, venueName: plan.venue.name)
        } catch {
            actionError = APIError.from(error).message
        }
    }
}

// MARK: - Rows

struct PlanRow: View {
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: Plan
    var isWorking = false
    /// Opens the place; the row's tap does the same through a hidden link.
    let open: () -> Void
    let toggleJoin: () -> Void

    private var lead: String {
        plan.isMine ? "You're going to" : "\(plan.owner.firstName) is going to"
    }

    private var joinedLine: String? {
        // You read as "you", listed first.
        let myId = session.me?.id
        var names = plan.joined.filter { $0.id != myId }.map(\.firstName)
        if plan.joined.contains(where: { $0.id == myId }) { names.insert("you", at: 0) }
        if plan.otherJoinCount > 0 { names.append("\(plan.otherJoinCount) more") }
        return names.isEmpty ? nil : "With \(Format.names(names))"
    }

    var body: some View {
        ZStack {
            // Hidden link: the whole row opens the place, without a chevron
            // squeezed between the text and the button.
            NavigationLink(value: plan.venue) { EmptyView() }.opacity(0)
            // At accessibility sizes the button goes under the text, not beside it.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout(alignment: .center, spacing: Space.m))
            layout {
                if !typeSize.isAccessibilitySize {
                    Avatar(name: plan.isMine ? (session.me?.firstName ?? "You") : plan.owner.firstName, size: 36)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(lead)
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                    Text(plan.venue.name)
                        .font(.venueName(.headline))
                    if let note = plan.note, !note.isEmpty {
                        Text(note).font(.subheadline).italic()
                    }
                    // So nobody says "I'm in" to a place that's closed.
                    HoursText(hours: plan.hours)
                    if let joinedLine {
                        Text(joinedLine).font(.footnote).foregroundStyle(Color.wtmSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open() }
                if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                if !plan.isMine {
                    if plan.viewerJoined {
                        Button(action: toggleJoin) {
                            // Not a Label: in a list row it can drop the words.
                            HStack(spacing: Space.xs) {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                                Text("You're in")
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                        .buttonStyle(.primaryCompact)
                        .disabled(isWorking)
                        .accessibilityLabel("You're in with \(plan.owner.firstName)")
                        .accessibilityInputLabels(["You're in", "Leave"])
                        .accessibilityAddTraits(.isSelected)
                        .accessibilityHint("Leaves this plan")
                    } else {
                        Button(action: toggleJoin) {
                            Text("I'm in").lineLimit(1).fixedSize().frame(minWidth: 44)
                        }
                        .buttonStyle(.secondary)
                        .disabled(isWorking)
                        .accessibilityLabel("I'm in with \(plan.owner.firstName)")
                        .accessibilityInputLabels(["I'm in"])
                        .accessibilityHint("Lets \(plan.owner.firstName) know you're coming")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Space.xs)
        .sensoryFeedback(.success, trigger: plan.viewerJoined)
    }
}

private struct GroupVoteRow: View {
    let pick: GroupPick

    private var detail: String {
        let place = pick.lockedOption?.venue.name ?? "the pick"
        switch pick.status {
        // "Going" only if you are: the organizer, or you said you're in.
        case .locked:
            if pick.viewerGoing { return "Going to \(place)" }
            return pick.planEnded == true ? "Plans changed" : "Locked: \(place)"
        case .cancelled: return "Cancelled"
        case .expired: return "Ended"
        case .voting:
            if let leading = pick.leadingOption { return "\(leading.venue.name) is ahead" }
            if pick.leaders.count > 1 { return "Tied: \(Format.names(pick.leaders.map(\.venue.name)))" }
            return pick.myVoteOptionId == nil ? "Waiting for your vote" : "Waiting for votes"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(pick.displayTitle).font(.headline)
            Text([pick.creator.isMe ? nil : "Started by \(pick.creator.firstName)", pick.anchorLabel, detail].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Color.wtmSecondary)
        }
        .padding(.vertical, 2)
    }
}

private struct FavoriteRow: View {
    let pick: Pick

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(pick.venue.name).font(.venueName(.headline))
            Text([pick.venue.kindAndPlace, Format.howFar(walk: pick.walkMinutes, meters: pick.distanceMeters)].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Color.wtmSecondary)
            if let reason = pick.reasons.first(where: \.isSocial) ?? pick.reasons.first {
                HStack(spacing: Space.s) {
                    if reason.isSocial, !pick.social.people.isEmpty {
                        AvatarStack(names: pick.social.people.map(\.firstName), size: 20)
                    }
                    Text(reason.text).font(.subheadline)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    FriendsView()
        .environment(Session())
        .environment(LocationService())
}
