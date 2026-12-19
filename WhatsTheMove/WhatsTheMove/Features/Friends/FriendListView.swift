//
//  FriendListView.swift
//  WhatsTheMove
//
//  Your friends, and requests waiting on you. Declining is silent: the request
//  just goes away.
//

import SwiftUI

struct FriendListView: View {
    @Environment(Session.self) private var session
    @State private var response: FriendsResponse?
    @State private var error: APIError?

    var body: some View {
        Group {
            if let response {
                List {
                    if !response.outgoing.isEmpty {
                        Section("Requested") {
                            ForEach(response.outgoing) { entry in personLink(entry) }
                        }
                    }
                    Section {
                        ForEach(response.friends) { entry in personLink(entry) }
                    }
                }
            } else if let error {
                ErrorStateView(error: error) { await load() }
            } else {
                LoadingView(label: "Loading friends")
            }
        }
        .navigationTitle("Friends")
        .task { await load() }
        .refreshable { await load() }
    }

    private func personLink(_ entry: FriendEntry) -> some View {
        NavigationLink {
            PersonView(userId: entry.user.id, name: entry.user.firstName)
        } label: {
            HStack(spacing: Space.m) {
                Avatar(name: entry.user.firstName, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.user.fullName)
                    Text("@\(entry.user.handle)").font(.subheadline).foregroundStyle(Color.wtmSecondary)
                }
            }
        }
    }

    private func load() async {
        do {
            response = try await APIClient.shared.get("friends")
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = APIError.from(error)
        }
    }
}

struct FriendRequestsView: View {
    @Environment(Session.self) private var session
    @State private var incoming: [FriendEntry] = []
    @State private var loaded = false
    @State private var working: String?
    @State private var errorMessage: String?

    var body: some View {
        List {
            if loaded && incoming.isEmpty {
                ContentUnavailableView("No requests", systemImage: "person.crop.circle.badge.checkmark", description: Text("You're all caught up."))
            }
            ForEach(incoming) { entry in
                HStack(spacing: Space.m) {
                    Avatar(name: entry.user.firstName, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.user.fullName)
                        Text(entry.mutualCount > 0 ? "@\(entry.user.handle) · \(entry.mutualCount) mutual" : "@\(entry.user.handle)")
                            .font(.subheadline)
                            .foregroundStyle(Color.wtmSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    Button {
                        respond(entry, accept: false)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.secondary)
                    .accessibilityLabel("Decline \(entry.user.firstName)")
                    Button {
                        respond(entry, accept: true)
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .buttonStyle(.primaryCompact)
                    .accessibilityLabel("Accept \(entry.user.firstName)")
                }
                .disabled(working == entry.id)
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(Color.wtmError)
            }
        }
        .navigationTitle("Requests")
        .task { await load() }
    }

    private func load() async {
        if let response: FriendsResponse = try? await APIClient.shared.get("friends") {
            incoming = response.incoming
        }
        loaded = true
    }

    private func respond(_ entry: FriendEntry, accept: Bool) {
        working = entry.id
        Task {
            defer { working = nil }
            do {
                if accept {
                    try await APIClient.shared.send("POST", "friends/\(entry.friendshipId)/accept")
                } else {
                    try await APIClient.shared.send("DELETE", "friends/\(entry.friendshipId)")
                }
                withAnimation { incoming.removeAll { $0.id == entry.id } }
                session.noteListChange()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}
