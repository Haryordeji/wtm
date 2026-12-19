//
//  PersonView.swift
//  WhatsTheMove
//
//  Someone's profile. Their saves and ratings show only to their friends, and
//  only if they share activity (DECISIONS D-015). Block and remove live here.
//

import SwiftUI

struct PersonView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    let userId: String
    var name: String = ""

    @State private var profile: UserProfile?
    @State private var error: APIError?
    @State private var working = false
    @State private var actionError: String?
    @State private var confirmingRemove = false
    @State private var confirmingBlock = false

    var body: some View {
        Group {
            if let profile {
                content(profile)
            } else if let error {
                if error.status == 404 {
                    ContentUnavailableView("Not available", systemImage: "person.slash", description: Text("This account doesn't exist or isn't available."))
                } else {
                    ErrorStateView(error: error) { await load() }
                }
            } else {
                LoadingView(label: "Loading profile")
            }
        }
        .navigationTitle(profile?.user.firstName ?? name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let profile, profile.relationship != .me {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if profile.relationship == .friends {
                            Button("Remove friend", systemImage: "person.badge.minus") { confirmingRemove = true }
                        }
                        Button("Block", systemImage: "hand.raised", role: .destructive) { confirmingBlock = true }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .task { await load() }
        .confirmationDialog("Remove \(profile?.user.firstName ?? "friend")?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove friend", role: .destructive) { remove() }
        } message: {
            Text("You'll stop seeing each other's plans and places. They aren't told.")
        }
        .confirmationDialog("Block \(profile?.user.firstName ?? "them")?", isPresented: $confirmingBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { block() }
        } message: {
            Text("You won't see each other anywhere on WTM, and you'll stop being friends. They aren't told. You can unblock in Settings.")
        }
    }

    private func content(_ profile: UserProfile) -> some View {
        List {
            Section {
                HStack(spacing: Space.l) {
                    Avatar(name: profile.user.firstName, size: 64)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(profile.user.fullName).font(.title2.weight(.semibold))
                        Text("@\(profile.user.handle)").foregroundStyle(Color.wtmSecondary)
                    }
                }
                .padding(.vertical, Space.s)
                relationshipAction(profile)
                if let actionError {
                    Text(actionError).font(.footnote).foregroundStyle(Color.wtmError)
                }
            }

            if let mutual = profile.mutualFriends, !mutual.isEmpty {
                Section("Mutual friends") {
                    Text(Format.names(mutual.map(\.firstName)))
                }
            }

            if let activity = profile.activity {
                if !activity.loved.isEmpty {
                    Section("Loves") {
                        ForEach(activity.loved) { venue in venueRow(venue) }
                    }
                }
                if !activity.saved.isEmpty {
                    Section("Wants to go") {
                        ForEach(activity.saved) { venue in venueRow(venue) }
                    }
                }
                if activity.loved.isEmpty && activity.saved.isEmpty {
                    Section {
                        Text("No places yet.").foregroundStyle(Color.wtmSecondary)
                    }
                }
            } else if profile.relationship == .friends && profile.activityPrivate == true {
                Section {
                    Label("\(profile.user.firstName) keeps their places private.", systemImage: "lock")
                        .foregroundStyle(Color.wtmSecondary)
                }
            } else if profile.relationship != .friends && profile.relationship != .me {
                Section {
                    Label("Places are shared with friends only.", systemImage: "lock")
                        .foregroundStyle(Color.wtmSecondary)
                }
            }
        }
    }

    private func venueRow(_ venue: Venue) -> some View {
        NavigationLink {
            VenueDetailView(venueId: venue.id, surface: .profile, preview: venue)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(venue.name).font(.venueName(.headline))
                Text(venue.kindAndPlace).font(.subheadline).foregroundStyle(Color.wtmSecondary)
            }
        }
    }

    @ViewBuilder
    private func relationshipAction(_ profile: UserProfile) -> some View {
        switch profile.relationship {
        case .none:
            Button("Add friend") { request() }.disabled(working)
        case .requestReceived:
            Button("Accept friend request") { accept(profile) }.disabled(working)
        case .requestSent:
            Button("Cancel request", role: .destructive) { remove() }.foregroundStyle(Color.wtmError).disabled(working)
        case .friends:
            Label("Friends", systemImage: "checkmark").foregroundStyle(Color.wtmSecondary)
        case .me, .blocked:
            EmptyView()
        }
    }

    // MARK: - Data

    private func load() async {
        do {
            profile = try await APIClient.shared.get("users/\(userId)")
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = APIError.from(error)
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        actionError = nil
        Task {
            defer { working = false }
            do {
                try await action()
                session.noteListChange()
                await load()
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }

    private func request() {
        run { try await APIClient.shared.send("POST", "friends/requests", body: ["userId": userId]) }
    }

    private func accept(_ profile: UserProfile) {
        guard let id = profile.friendshipId else { return }
        run { try await APIClient.shared.send("POST", "friends/\(id)/accept") }
    }

    private func remove() {
        guard let id = profile?.friendshipId else { return }
        run { try await APIClient.shared.send("DELETE", "friends/\(id)") }
    }

    private func block() {
        working = true
        Task {
            defer { working = false }
            do {
                try await APIClient.shared.send("POST", "users/\(userId)/block")
                session.noteListChange()
                dismiss()
            } catch {
                actionError = APIError.from(error).message
            }
        }
    }
}
