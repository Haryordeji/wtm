//
//  UserSearchView.swift
//  WhatsTheMove
//
//  User search with API integration
//

import SwiftUI

struct UserSearchView: View {
    @Binding var friendshipIdMap: [String: String]
    @Binding var closeFriendshipIdMap: [String: String]
    
    @State private var searchText = ""
    @State private var searchResults: [User] = []
    @State private var isSearching = false
    @State private var selectedUser: User? = nil
    @State private var searchError: String? = nil
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search Bar
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.gray)
                    
                    TextField("Search by username or name", text: $searchText)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .onChange(of: searchText) { oldValue, newValue in
                            Task {
                                await performSearch()
                            }
                        }
                    
                    if !searchText.isEmpty {
                        Button(action: {
                            searchText = ""
                            searchResults = []
                            searchError = nil
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.gray)
                        }
                    }
                }
                .padding()
                .background(Color.gray.opacity(0.1))
                .cornerRadius(10)
                .padding()
                
                // Results
                if isSearching {
                    ProgressView()
                        .frame(maxHeight: .infinity)
                } else if searchText.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundColor(.gray.opacity(0.5))
                        Text("Search for users")
                            .font(.headline)
                            .foregroundColor(.gray)
                        Text("Find friends by username or name")
                            .font(.subheadline)
                            .foregroundColor(.gray.opacity(0.8))
                    }
                    .frame(maxHeight: .infinity)
                } else if searchResults.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: searchError == nil ? "person.slash" : "wifi.slash")
                            .font(.system(size: 40))
                            .foregroundColor(.gray.opacity(0.5))
                        Text(searchError ?? "No users found")
                            .font(.headline)
                            .foregroundColor(.gray)
                        if searchError != nil {
                            Button("Retry") {
                                Task { await performSearch() }
                            }
                            .foregroundColor(.tmOrange)
                        }
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    List {
                        ForEach(searchResults) { user in
                            SearchResultRow(user: user) {
                                selectedUser = user
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Find Users")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.tmOrange)
                }
            }
            .sheet(item: $selectedUser) { user in
                if let index = searchResults.firstIndex(where: { $0.id == user.id }) {
                    UserProfileCard(
                        user: $searchResults[index],
                        friendshipId: friendshipIdMap[user.backendId],
                        closeFriendshipId: closeFriendshipIdMap[user.backendId],
                        onFriendshipChange: {
                            // Refresh search results
                            Task {
                                await performSearch()
                            }
                        }
                    )
                }
            }
        }
    }
    
    @MainActor
    private func performSearch() async {
        guard searchText.count >= 2 else {
            searchResults = []
            searchError = nil
            return
        }

        isSearching = true
        searchError = nil

        do {
            let results = try await APIClient.shared.searchUsers(query: searchText)
            searchResults = results.map { $0.toUser() }
        } catch {
            print("Search failed: \(error)")
            searchError = error.localizedDescription
            searchResults = []
        }

        isSearching = false
    }
}

// MARK: - SearchResultRow Component

struct SearchResultRow: View {
    let user: User
    let onTap: () -> Void
    
    var statusText: String? {
        switch user.friendshipStatus {
        case .friends: return "Friends"
        case .pendingOutgoing: return "Requested"
        case .pendingIncoming: return "Respond"
        case .none: return nil
        }
    }
    
    var statusColor: Color {
        switch user.friendshipStatus {
        case .friends: return .green
        case .pendingOutgoing: return .orange
        case .pendingIncoming: return .blue
        case .none: return .gray
        }
    }
    
    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.tmOrange.opacity(0.2))
                .frame(width: 50, height: 50)
                .overlay(
                    Image(systemName: "person.fill")
                        .foregroundColor(.tmOrange)
                )
            
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName)
                    .font(.headline)
                
                Text("@\(user.username)")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            
            Spacer()
            
            if let status = statusText {
                Text(status)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(statusColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(statusColor.opacity(0.15))
                    .cornerRadius(12)
            }
            
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.gray)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}


#Preview {
    struct PreviewWrapper: View {
        @State var users: [User] = []
        @State var friendshipMap: [String: String] = [:]
        @State var closeFriendMap: [String: String] = [:]
        
        var body: some View {
            UserSearchView(
                friendshipIdMap: $friendshipMap,
                closeFriendshipIdMap: $closeFriendMap
            )
        }
    }
    return PreviewWrapper()
}
