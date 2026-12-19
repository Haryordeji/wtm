//
//  GroupVoteView.swift
//  WhatsTheMove
//
//  A group vote in progress: three options, who voted for what, the link to
//  share, and (for the organizer) swap an option or lock in the winner.
//  Refreshes every 10 seconds while voting is open.
//

import SwiftUI
import MapKit

struct GroupVoteView: View {
    @Environment(Session.self) private var session
    let pickId: String
    var initial: GroupPick?
    /// Set when the vote was just created in a sheet: shows Done instead of
    /// a Back button that would lead to the creation form.
    var onDone: (() -> Void)?

    @State private var pick: GroupPick?
    @State private var error: APIError?
    @State private var working: String?
    @State private var actionError: String?
    @State private var confirmingLock = false
    @State private var confirmingCancel = false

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
        .safeAreaInset(edge: .bottom) {
            // The organizer's one main action, once someone has voted.
            if let pick, pick.creator.isMe, pick.status == .voting, let leading = pick.leadingOption {
                Button("Lock in \(leading.venue.name)") { confirmingLock = true }
                    .buttonStyle(.primary)
                    .disabled(working != nil)
                    .padding(.horizontal, Space.l)
                    .padding(.vertical, Space.s)
                    .background(.bar)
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
        .confirmationDialog("Lock in which place?", isPresented: $confirmingLock, titleVisibility: .visible) {
            if let pick {
                ForEach(pick.options.sorted { $0.voteCount > $1.voteCount }) { option in
                    Button("\(option.venue.name) (\(option.voteCount) \(option.voteCount == 1 ? "vote" : "votes"))") { lock(option) }
                }
            }
        } message: {
            Text("Everyone sees the final pick, and it becomes your plan for tonight.")
        }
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
                        .foregroundStyle(.secondary)
                }

                if pick.status == .locked, let option = pick.lockedOption {
                    LockedBanner(option: option)
                } else if pick.status == .voting {
                    // Primary only until there's something to lock in.
                    shareCard(pick, isPrimary: pick.creator.isMe && pick.leadingOption == nil)
                }

                VStack(spacing: Space.m) {
                    ForEach(pick.options.sorted { $0.position < $1.position }) { option in
                        OptionCard(
                            option: option,
                            isMyVote: pick.myVoteOptionId == option.id,
                            isWinner: pick.lockedVenueId == option.venue.id,
                            isOpen: pick.status == .voting,
                            canSwap: pick.creator.isMe && pick.status == .voting && option.voteCount == 0,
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
        case .locked: return "It's decided"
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
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            let link = ShareLink(item: AppConfig.voteLink(token: pick.token), subject: Text(pick.displayTitle), message: Text("Vote where we go tonight")) {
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
                    // Also here for locking before anyone has voted.
                    Button("Lock in a place") { confirmingLock = true }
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

    private func lock(_ option: GroupOption) {
        perform(nil) { try await APIClient.shared.send("POST", "picks/\(pickId)/lock", body: ["optionId": option.id]) }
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
                    Text(option.venue.name)
                        .font(.venueName(.title3))
                    Text(option.venue.kindAndPlace)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HoursText(hours: option.hours)
                }
                Spacer()
                if isWinner {
                    Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(.tint)
                        .accessibilityLabel("The pick")
                }
            }

            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(option.reasons.filter { $0.kind != "hours" }, id: \.self) { ReasonRow(reason: $0) }
            }

            // Voters you can't see by name (not your friends) are a count:
            // "Maya and 2 others", or "2 votes" when there are no names.
            let voterText = option.voters.isEmpty
                ? "\(option.voteCount) \(option.voteCount == 1 ? "vote" : "votes")"
                : Format.names(option.voters, others: option.otherVoterCount ?? 0)
            HStack(spacing: Space.s) {
                if option.voteCount == 0 {
                    Text("No votes yet").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    if !option.voters.isEmpty { AvatarStack(names: option.voters, size: 22) }
                    Text(voterText).font(.subheadline.weight(.medium))
                }
                Spacer()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(option.voteCount == 0 ? "No votes yet" : "\(option.voteCount) \(option.voteCount == 1 ? "vote" : "votes"): \(voterText)")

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
            if isMyVote || isWinner {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.wtmAccent, lineWidth: 2)
            }
        }
        .opacity(isWorking ? 0.6 : 1)
        .sensoryFeedback(.selection, trigger: isMyVote)
    }
}

private struct LockedBanner: View {
    let option: GroupOption

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("You're going to \(option.venue.name)")
                .font(.headline)
            Text("It's on your plans for tonight. Friends who voted are in.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Directions") {
                let item = MKMapItem(placemark: MKPlacemark(coordinate: option.venue.coordinate))
                item.name = option.venue.name
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                EventLogger.shared.directions(venueId: option.venue.id, surface: .group)
            }
            .buttonStyle(.primary)
        }
        .cardBackground()
    }
}
