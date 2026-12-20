//
//  GroupVoteView.swift
//  WhatsTheMove
//
//  A group vote in progress: three options, who voted for what, the link to
//  share, and (for the organizer) swap an option or lock in the winner.
//  Refreshes every 10 seconds while voting is open.
//

import SwiftUI

struct GroupVoteView: View {
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    let pickId: String
    var initial: GroupPick?
    /// Set when the vote was just created in a sheet: shows Done instead of
    /// a Back button that would lead to the creation form.
    var onDone: (() -> Void)?

    @State private var pick: GroupPick?
    @State private var error: APIError?
    @State private var working: String?
    @State private var actionError: String?
    /// Lock in this option, after a confirmation that says what it replaces.
    @State private var lockTarget: GroupOption?
    /// Choose which option to lock (a tie, or locking early from the menu).
    @State private var choosingLock = false
    @State private var confirmingCancel = false
    /// Your commitment tonight, for "this replaces your plan at X".
    @State private var currentPlan: Plan?
    /// Joining the locked plan would replace this one: ask first.
    @State private var pendingSwitch: Plan?
    @State private var reminderOffer: ReminderOffer?

    var body: some View {
        Group {
            if let pick {
                content(pick)
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingView(label: "Loading vote")
            }
        }
        .background(Color.wtmPage)
        .navigationTitle(pick?.displayTitle ?? "Group vote")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(onDone != nil)
        .toolbar { toolbar }
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            // The organizer's main action, once the result is clear: the leader
            // can't be caught, or everyone has voted (a tie asks which). Until
            // then, locking early is in the menu.
            if let pick, pick.creator.isMe, pick.status == .voting {
                if pick.isDecided, let leader = pick.leadingOption {
                    lockButton(typeSize.isAccessibilitySize ? "Lock it in" : "Lock in \(leader.venue.name)") { lockTarget = leader }
                } else if pick.waitingCount == 0, pick.leaders.count > 1 {
                    lockButton("Lock in…") { choosingLock = true }
                }
            }
        }
        .task {
            if pick == nil { pick = initial }
            // Poll while the vote is open; stops when the view goes away.
            while !Task.isCancelled {
                await load()
                if pick?.status != .voting { break }
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .confirmationDialog(
            lockTarget.map { "Lock in \($0.venue.name)?" } ?? "",
            isPresented: Binding(get: { lockTarget != nil }, set: { if !$0 { lockTarget = nil } }),
            titleVisibility: .visible,
            presenting: lockTarget
        ) { option in
            Button("Lock in \(option.venue.name)") { lock(option) }
            Button("Not yet", role: .cancel) {}
        } message: { option in
            Text(lockMessage(for: option))
        }
        .confirmationDialog("Lock in which place?", isPresented: $choosingLock, titleVisibility: .visible) {
            if let pick {
                ForEach(pick.options.sorted { $0.voteCount > $1.voteCount }) { option in
                    Button("\(option.venue.name) (\(option.voteCount) \(option.voteCount == 1 ? "vote" : "votes"))") { lock(option) }
                }
            }
        } message: {
            Text(lockMessage(for: nil))
        }
        .confirmationDialog(
            "Switch your plan?",
            isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } }),
            titleVisibility: .visible,
            presenting: pendingSwitch
        ) { old in
            if let pick, let planId = pick.plan?.id, let option = pick.lockedOption {
                Button("Join \(pick.creator.firstName) at \(option.venue.name)") { Task { await join(planId, replacing: old) } }
            }
            Button("Keep \(old.venue.name)", role: .cancel) {}
        } message: { old in
            Text(PlanActions.switchMessage(from: old))
        }
        .reminderOffer($reminderOffer)
        .confirmationDialog("Cancel this vote?", isPresented: $confirmingCancel, titleVisibility: .visible) {
            Button("Cancel vote", role: .destructive) { cancelVote() }
        } message: {
            Text("The link stops working for everyone.")
        }
    }

    // MARK: - Content

    private func content(_ pick: GroupPick) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(statusTitle(pick))
                        .font(.system(.title, design: .serif).weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(statusLine(pick))
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                }

                if pick.status == .locked, let option = pick.lockedOption {
                    LockedBanner(
                        pick: pick,
                        option: option,
                        otherPlan: currentPlan.flatMap { $0.venue.id == option.venue.id ? nil : $0 },
                        isWorking: working == "join",
                        join: { joinLocked() }
                    )
                } else if pick.status == .voting {
                    // Primary only until there's something to lock in.
                    shareCard(pick, isPrimary: pick.creator.isMe && pick.leadingOption == nil)
                }

                VStack(spacing: Space.m) {
                    ForEach(pick.options.sorted { $0.position < $1.position }) { option in
                        OptionCard(
                            option: option,
                            isMyVote: pick.myVoteOptionId == option.id,
                            viewerName: session.me?.firstName,
                            // Not marked as the pick once the organizer left it.
                            isWinner: pick.lockedVenueId == option.venue.id && pick.planEnded != true,
                            isOpen: pick.status == .voting,
                            // One swap at a time: two at once could land on the same place.
                            canSwap: pick.creator.isMe && pick.status == .voting && option.voteCount == 0 && working == nil,
                            isWorking: working == option.id,
                            vote: { vote(option) },
                            swap: { swap(option) }
                        )
                    }
                }

                if let actionError {
                    Text(actionError).font(.footnote).foregroundStyle(Color.wtmError)
                }

            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.l)
        }
        .refreshable { await load() }
    }

    private func statusTitle(_ pick: GroupPick) -> String {
        switch pick.status {
        case .voting: return pick.myVoteOptionId == nil ? "Where are we going tonight?" : "Your vote is in"
        case .locked: return pick.planEnded == true ? "Plans changed" : "It's decided"
        case .cancelled: return "This vote was cancelled"
        case .expired: return "This vote has ended"
        }
    }

    private func statusLine(_ pick: GroupPick) -> String {
        var parts: [String] = []
        if let area = pick.anchorLabel { parts.append("Around \(area)") }
        parts.append("\(pick.memberCount) \(pick.memberCount == 1 ? "person" : "people")")
        let otherWaiting = pick.otherWaitingCount ?? 0
        if pick.status == .voting, !pick.waitingOn.isEmpty || otherWaiting > 0 {
            // Your own name reads as "you", listed first.
            var names = pick.waitingOn
            if let mine = pick.myName, let index = names.firstIndex(of: mine) {
                names.remove(at: index)
                names.insert("you", at: 0)
            }
            parts.append("Waiting on \(Format.names(names, others: otherWaiting))")
        }
        if !pick.creator.isMe { parts.append("Started by \(pick.creator.firstName)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func shareCard(_ pick: GroupPick, isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Send it to the group chat. Anyone with the link can vote, no app needed.")
                .font(.subheadline)
                .foregroundStyle(Color.wtmSecondary)
                .fixedSize(horizontal: false, vertical: true)
            let link = ShareLink(item: AppConfig.voteLink(token: pick.token), subject: Text(pick.displayTitle), message: Text("Vote on where we're going tonight")) {
                Label("Share vote link", systemImage: "square.and.arrow.up")
            }
            if isPrimary {
                link.buttonStyle(.primary)
            } else {
                link.buttonStyle(.secondaryWide)
            }
        }
        .cardBackground()
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let onDone {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone)
            }
        }
        if let pick, pick.creator.isMe, pick.status == .voting {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // Locking before the result is clear.
                    Button("Lock in a place") { choosingLock = true }
                    Button("Cancel vote", role: .destructive) { confirmingCancel = true }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    // MARK: - Data

    private func load() async {
        do {
            let response: GroupPickResponse = try await APIClient.shared.get("picks/\(pickId)")
            pick = response.pick
            error = nil
            // What a lock would replace (organizer), or your plan if you're not in (locked).
            let pick = response.pick
            if (pick.status == .voting && pick.creator.isMe) || (pick.status == .locked && !pick.viewerGoing && pick.planEnded != true) {
                currentPlan = await PlanActions.current()
            }
        } catch is CancellationError {
        } catch {
            if pick == nil { self.error = APIError.from(error) }
        }
    }

    private func perform(_ optionId: String?, _ request: @escaping () async throws -> GroupPickResponse) {
        working = optionId ?? "all"
        actionError = nil
        Task {
            defer { working = nil }
            do {
                pick = try await request().pick
                session.noteChange()
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    private func vote(_ option: GroupOption) {
        perform(option.id) { try await APIClient.shared.send("POST", "picks/\(pickId)/vote", body: ["optionId": option.id]) }
    }

    private func swap(_ option: GroupOption) {
        perform(option.id) { try await APIClient.shared.send("POST", "picks/\(pickId)/reroll", body: ["optionId": option.id]) }
    }

    private func lockButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.primary)
            .disabled(working != nil)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            .background(.bar)
    }

    /// What locking does, including the plan it replaces (one commitment per night).
    private func lockMessage(for option: GroupOption?) -> String {
        var text = "It becomes your plan for tonight and everyone sees the pick. Friends who voted can say they're in."
        if let current = currentPlan, current.venue.id != option?.venue.id {
            text += " " + PlanActions.switchMessage(from: current)
        }
        return text
    }

    private func lock(_ option: GroupOption) {
        let replaced = currentPlan.flatMap { $0.venue.id == option.venue.id ? nil : $0 }
        working = "all"
        actionError = nil
        Task {
            defer { working = nil }
            do {
                let response: GroupPickResponse = try await APIClient.shared.send("POST", "picks/\(pickId)/lock", body: ["optionId": option.id])
                pick = response.pick
                PlanActions.replaced(replaced)
                currentPlan = nil
                session.noteChange()
                reminderOffer = await CheckInReminder.scheduleOrOffer(venueId: option.venue.id, venueName: option.venue.name)
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    /// "I'm in" on the organizer's plan, asking first if it replaces yours.
    private func joinLocked() {
        guard let planId = pick?.plan?.id else { return }
        working = "join"
        Task {
            let current = await PlanActions.current()
            if let current, current.id != planId {
                working = nil
                pendingSwitch = current
            } else {
                await join(planId, replacing: nil)
            }
        }
    }

    private func join(_ planId: String, replacing old: Plan?) async {
        working = "join"
        actionError = nil
        defer { working = nil }
        do {
            try await APIClient.shared.send("POST", "plans/\(planId)/join")
            PlanActions.replaced(old)
            session.noteChange()
            await load()
            if let option = pick?.lockedOption {
                reminderOffer = await CheckInReminder.scheduleOrOffer(venueId: option.venue.id, venueName: option.venue.name)
            }
        } catch {
            actionError = APIError.from(error).message
        }
    }

    private func cancelVote() {
        Task {
            do {
                try await APIClient.shared.send("DELETE", "picks/\(pickId)")
                await load()
                session.noteChange()
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }
}

// MARK: - Pieces

private struct OptionCard: View {
    let option: GroupOption
    let isMyVote: Bool
    /// Your first name, to show your own vote as "You".
    let viewerName: String?
    let isWinner: Bool
    let isOpen: Bool
    let canSwap: Bool
    let isWorking: Bool
    let vote: () -> Void
    let swap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    // In words, not only the outline and seal.
                    if isWinner {
                        Text("The pick")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.wtmAccent)
                    }
                    Text(option.venue.name)
                        .font(.venueName(.title3))
                    Text(option.venue.kindAndPlace)
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                    HoursText(hours: option.hours)
                }
                Spacer()
                if isWinner {
                    Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }

            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(option.reasons.filter { $0.kind != "hours" }, id: \.self) { ReasonRow(reason: $0) }
            }

            // Voters you can't see by name (not your friends) are a count:
            // "Maya and 2 others", or "2 votes" when there are no names. Your
            // own vote reads "You", first.
            let voterText = option.voters.isEmpty
                ? "\(option.voteCount) \(option.voteCount == 1 ? "vote" : "votes")"
                : Format.names(voterNames(you: "You"), others: option.otherVoterCount ?? 0)
            HStack(spacing: Space.s) {
                if option.voteCount == 0 {
                    Text(isOpen ? "No votes yet" : "No votes").font(.subheadline).foregroundStyle(Color.wtmSecondary)
                } else {
                    if !option.voters.isEmpty { AvatarStack(names: voterNames(you: nil), size: 22) }
                    Text(voterText).font(.subheadline.weight(.medium))
                }
                Spacer()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(option.voteCount == 0 ? (isOpen ? "No votes yet" : "No votes") : "\(option.voteCount) \(option.voteCount == 1 ? "vote" : "votes"): \(voterText)")

            if isOpen {
                HStack(spacing: Space.s) {
                    if isMyVote {
                        Label("Your vote", systemImage: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.tint)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        Button("Vote for this", action: vote)
                            .buttonStyle(.secondaryWide)
                            .disabled(isWorking)
                    }

                    if canSwap {
                        Button(action: swap) {
                            Label("Swap", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.secondary)
                        .disabled(isWorking)
                        .accessibilityHint("Replaces this option with another place")
                    }
                }
            }
        }
        .cardBackground()
        .overlay {
            // While voting, your choice; after, only the result ("You" in the
            // voter line still says which was yours).
            if (isOpen && isMyVote) || isWinner {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.wtmAccent, lineWidth: 2)
            }
        }
        .opacity(isWorking ? 0.6 : 1)
        .sensoryFeedback(.selection, trigger: isMyVote)
    }

    /// The named voters with you first: "You" in text (pass the label), your
    /// initial in avatars (pass nil). The server names you like anyone else.
    private func voterNames(you label: String?) -> [String] {
        guard isMyVote, let me = viewerName, let index = option.voters.firstIndex(of: me) else { return option.voters }
        var names = option.voters
        names.remove(at: index)
        return [label ?? me] + names
    }
}

/// The result, told from where you actually stand: going (directions), or
/// not yet (the organizer's plan with "I'm in"). Locking signs up only the
/// organizer, so nobody is told they're going somewhere they didn't choose.
private struct LockedBanner: View {
    @Environment(LocationService.self) private var location
    let pick: GroupPick
    let option: GroupOption
    /// Your plan tonight somewhere else, if any.
    let otherPlan: Plan?
    let isWorking: Bool
    let join: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if pick.viewerGoing {
                Text("You're going to \(option.venue.name)")
                    .font(.headline)
                Text(pick.creator.isMe ? "It's your plan for tonight. Friends who voted can say they're in." : "You're in on \(pick.creator.firstName)'s plan.")
                    .font(.subheadline)
                    .foregroundStyle(Color.wtmSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Directions") {
                    EventLogger.shared.directions(venueId: option.venue.id, surface: .group)
                    option.venue.openDirections(from: location.lastFix)
                }
                .buttonStyle(.primary)
            } else if pick.planEnded == true {
                // Nobody should head to a place the organizer left. The
                // page's title already says "Plans changed".
                Text(pick.creator.isMe
                     ? "You locked in \(option.venue.name), then changed plans. Friends who open this vote see it's off."
                     : "\(pick.creator.firstName) locked in \(option.venue.name), then changed plans. Check with them before you head out.")
                    .font(.subheadline)
                    .foregroundStyle(Color.wtmSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(pick.creator.isMe ? "You locked in \(option.venue.name)" : "\(pick.creator.firstName) locked in \(option.venue.name)")
                    .font(.headline)
                if pick.creator.isMe {
                    // The organizer's plan is gone: they made another one or cancelled it.
                    Text("It's no longer your plan tonight.")
                        .font(.subheadline)
                        .foregroundStyle(Color.wtmSecondary)
                } else if pick.plan != nil {
                    if let otherPlan {
                        Text("Your plan tonight: \(otherPlan.venue.name)")
                            .font(.subheadline)
                            .foregroundStyle(Color.wtmSecondary)
                    }
                    ProgressButton(title: "I'm in", isWorking: isWorking, action: join)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}
