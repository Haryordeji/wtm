//
//  AddFriendsView.swift
//  WhatsTheMove
//
//  Find people by username or name. Blocked people never appear (the server
//  hides them both ways). Pending requests carry no signal until accepted.
//

import SwiftUI

struct AddFriendsView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [UserSearchResult] = []
    @State private var searching = false
    @State private var working: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if query.count < 2 {
                    Section {
                        if let me = session.me {
                            ShareLink(item: "Add me on WTM: @\(me.handle)") {
                                Label("Share your username", systemImage: "square.and.arrow.up")
                            }
                        }
                    } footer: {
                        Text("Friends find you by @\(session.me?.handle ?? "username").")
                    }
                } else if searching && results.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ForEach(results) { user in
                        HStack(spacing: Space.m) {
                            Avatar(name: user.firstName, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(user.firstName) \(user.lastName)").font(.body)
                                Text(subtitle(user)).font(.subheadline).foregroundStyle(Color.wtmSecondary)
                            }
                            .accessibilityElement(children: .combine)
                            Spacer()
                            relationshipButton(user)
                        }
                    }
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(Color.wtmError)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Username or name")
            .textInputAutocapitalization(.never)
            .task(id: query) { await search() }
            .navigationTitle("Add friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func subtitle(_ user: UserSearchResult) -> String {
        var parts = ["@\(user.handle)"]
        if user.mutualCount > 0 { parts.append(user.mutualCount == 1 ? "1 mutual friend" : "\(user.mutualCount) mutual friends") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func relationshipButton(_ user: UserSearchResult) -> some View {
        switch user.relationship {
        case .none:
            Button("Add") { request(user) }
                .buttonStyle(.primaryCompact)
                .disabled(working == user.id)
        case .requestReceived:
            Button("Accept") { request(user) }
                .buttonStyle(.primaryCompact)
                .disabled(working == user.id)
        case .requestSent:
            Text("Requested").font(.subheadline).foregroundStyle(Color.wtmSecondary)
        case .friends:
            Text("Friends").font(.subheadline).foregroundStyle(Color.wtmSecondary)
        case .me, .blocked:
            EmptyView()
        }
    }

    private func search() async {
        errorMessage = nil
        guard query.count >= 2 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(300)) // debounce; the next keystroke cancels this
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let response: UserSearchResponse = try await APIClient.shared.get("users/search", query: ["q": query])
            guard !Task.isCancelled else { return }
            results = response.users
        } catch is CancellationError {
        } catch {
            errorMessage = APIError.from(error).message
        }
    }

    private func request(_ user: UserSearchResult) {
        working = user.id
        Task {
            defer { working = nil }
            do {
                struct Result: Decodable { let friendshipId: String; let status: String }
                let result: Result = try await APIClient.shared.send("POST", "friends/requests", body: ["userId": user.id])
                if let index = results.firstIndex(where: { $0.id == user.id }) {
                    results[index].relationship = result.status == "accepted" ? .friends : .requestSent
                    results[index].friendshipId = result.friendshipId
                }
                session.noteListChange()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}
