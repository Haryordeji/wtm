//
//  ProfileView.swift
//  TheMove
//

import SwiftUI

struct ProfileView: View {
    @Binding var users: [User]
    @State private var currentProfile = SampleData.currentUserProfile
    @State private var selectedUser: User? = nil
    @State private var showingUserDetail = false
    @State private var showingSearch = false
    @State private var searchText = ""
    
    var friends: [User] {
        users.filter { $0.isFriend }
    }
    
    var incomingFriendRequests: [User] {
        users.filter { $0.friendshipStatus == .pendingIncoming }
    }
    
    var incomingCloseFriendRequests: [User] {
        users.filter { $0.closeFriendStatus == .pendingIncoming }
    }
    
    var hasIncomingRequests: Bool {
        !incomingFriendRequests.isEmpty || !incomingCloseFriendRequests.isEmpty
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Profile Header
                    profileHeader
                    
                    // Edit Profile Button
                    Button(action: {}) {
                        Text("Edit Profile")
                            .font(.headline)
                            .foregroundColor(.tmOrange)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.tmOrange.opacity(0.1))
                            .cornerRadius(12)
                    }
                    .padding(.horizontal, 40)
                    
                    // Incoming Requests Section
                    if hasIncomingRequests {
                        requestsSection
                    }
                    
                    // Friends Section
                    friendsSection
                }
                .padding(.bottom, 20)
            }
            .background(Color.tmBackground)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { showingSearch = true }) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.tmOrange)
                    }
                }
            }
            .sheet(isPresented: $showingSearch) {
                UserSearchView(users: $users)
            }
            .sheet(item: $selectedUser) { user in
                if let index = users.firstIndex(where: { $0.id == user.id }) {
                    UserProfileCard(user: $users[index], isFriend: user.isFriend)
                }
            }
        }
    }
    
    private var profileHeader: some View {
        VStack(spacing: 12) {
            Circle()
                .fill(Color.tmOrange.opacity(0.2))
                .frame(width: 100, height: 100)
                .overlay(
                    Image(systemName: "person.fill")
                        .font(.system(size: 45))
                        .foregroundColor(.tmOrange)
                )
                .padding(.top, 20)
            
            VStack(spacing: 8) {
                Text(currentProfile.displayName)
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("@\(currentProfile.username)")
                    .font(.subheadline)
                    .foregroundColor(.gray)
                
                HStack(spacing: 16) {
                    Label("\(currentProfile.age)", systemImage: "calendar")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Label(currentProfile.college, systemImage: "graduationcap.fill")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 4)
            }
        }
    }
    
    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Requests")
                .font(.title3)
                .fontWeight(.bold)
                .padding(.horizontal)
            
            VStack(spacing: 0) {
                // Friend Requests
                ForEach(incomingFriendRequests) { user in
                    RequestRow(
                        user: user,
                        requestType: .friend,
                        onAccept: { acceptFriendRequest(user) },
                        onDecline: { declineFriendRequest(user) }
                    )
                    Divider().padding(.leading, 70)
                }
                
                // Close Friend Requests
                ForEach(incomingCloseFriendRequests) { user in
                    RequestRow(
                        user: user,
                        requestType: .closeFriend,
                        onAccept: { acceptCloseFriendRequest(user) },
                        onDecline: { declineCloseFriendRequest(user) }
                    )
                    if user.id != incomingCloseFriendRequests.last?.id {
                        Divider().padding(.leading, 70)
                    }
                }
            }
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
            .padding(.horizontal)
        }
    }
    
    private var friendsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Friends")
                    .font(.title3)
                    .fontWeight(.bold)
                
                Text("(\(friends.count))")
                    .font(.title3)
                    .foregroundColor(.gray)
                
                Spacer()
            }
            .padding(.horizontal)
            
            if friends.isEmpty {
                VStack(spacing: 8) {
                    Text("No friends yet")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    Text("Search for users to add friends")
                        .font(.caption)
                        .foregroundColor(.gray.opacity(0.8))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                VStack(spacing: 0) {
                    ForEach(friends) { user in
                        FriendRow(user: user) {
                            selectedUser = user
                        }
                        if user.id != friends.last?.id {
                            Divider().padding(.leading, 70)
                        }
                    }
                }
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
                .padding(.horizontal)
            }
        }
        .padding(.top, 8)
    }
    
    // MARK: - Actions
    private func acceptFriendRequest(_ user: User) {
        if let index = users.firstIndex(where: { $0.id == user.id }) {
            users[index].friendshipStatus = .friends
        }
    }
    
    private func declineFriendRequest(_ user: User) {
        if let index = users.firstIndex(where: { $0.id == user.id }) {
            users[index].friendshipStatus = .none
        }
    }
    
    private func acceptCloseFriendRequest(_ user: User) {
        if let index = users.firstIndex(where: { $0.id == user.id }) {
            users[index].closeFriendStatus = .closeFriends
        }
    }
    
    private func declineCloseFriendRequest(_ user: User) {
        if let index = users.firstIndex(where: { $0.id == user.id }) {
            users[index].closeFriendStatus = .none
        }
    }
}

// MARK: - Request Row
enum RequestType {
    case friend
    case closeFriend
}

struct RequestRow: View {
    let user: User
    let requestType: RequestType
    let onAccept: () -> Void
    let onDecline: () -> Void
    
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
                
                Text(requestType == .friend ? "wants to be friends" : "wants to be close friends")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            
            Spacer()
            
            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Image(systemName: "xmark")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.gray)
                        .frame(width: 36, height: 36)
                        .background(Color.gray.opacity(0.15))
                        .clipShape(Circle())
                }
                
                Button(action: onAccept) {
                    Image(systemName: "checkmark")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.tmOrange)
                        .clipShape(Circle())
                }
            }
        }
        .padding()
    }
}

// MARK: - Friend Row
struct FriendRow: View {
    let user: User
    let onTap: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .fill(Color.tmOrange.opacity(0.2))
                    .frame(width: 50, height: 50)
                    .overlay(
                        Image(systemName: "person.fill")
                            .foregroundColor(.tmOrange)
                    )
                
                if user.isCloseFriend {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundColor(.tmOrange)
                        )
                        .offset(x: 4, y: 4)
                }
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName)
                    .font(.headline)
                
                Text("@\(user.username)")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            
            Spacer()
            
            if user.closeFriendStatus == .pendingOutgoing {
                Text("Pending")
                    .font(.caption)
                    .foregroundColor(.tmOrange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.tmOrange.opacity(0.1))
                    .cornerRadius(8)
            }
            
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.gray)
        }
        .padding()
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
    }
}

// MARK: - User Search View
struct UserSearchView: View {
    @Binding var users: [User]
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss
    @State private var selectedUser: User? = nil
    
    var searchResults: [User] {
        guard !searchText.isEmpty else { return [] }
        return users.filter {
            $0.username.lowercased().contains(searchText.lowercased()) ||
            $0.displayName.lowercased().contains(searchText.lowercased())
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Search Bar
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.gray)
                    
                    TextField("Search by username", text: $searchText)
                        .autocapitalization(.none)
                    
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.gray)
                        }
                    }
                }
                .padding()
                .background(Color.gray.opacity(0.1))
                .cornerRadius(10)
                .padding()
                
                if searchText.isEmpty {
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
                        Image(systemName: "person.slash")
                            .font(.system(size: 40))
                            .foregroundColor(.gray.opacity(0.5))
                        Text("No users found")
                            .font(.headline)
                            .foregroundColor(.gray)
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
                if let index = users.firstIndex(where: { $0.id == user.id }) {
                    UserProfileCard(user: $users[index], isFriend: user.isFriend)
                }
            }
        }
    }
}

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

// MARK: - User Profile Card
struct UserProfileCard: View {
    @Binding var user: User
    let isFriend: Bool
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // Profile Picture
                ZStack(alignment: .bottomTrailing) {
                    Circle()
                        .fill(Color.tmOrange.opacity(0.2))
                        .frame(width: 120, height: 120)
                        .overlay(
                            Image(systemName: "person.fill")
                                .font(.system(size: 55))
                                .foregroundColor(.tmOrange)
                        )
                    
                    if user.isCloseFriend {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 36, height: 36)
                            .overlay(
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.tmOrange)
                            )
                            .shadow(color: .black.opacity(0.1), radius: 2)
                            .offset(x: 8, y: 8)
                    }
                }
                .padding(.top, 30)
                
                // Status Badge
                statusBadge
                
                // Profile Info
                VStack(spacing: 20) {
                    InfoRow(label: "Name", value: user.displayName)
                    InfoRow(label: "Username", value: "@\(user.username)")
                    
                    HStack(spacing: 40) {
                        InfoColumn(label: "Age", value: "\(user.age)")
                        InfoColumn(label: "College", value: user.college)
                    }
                }
                .padding(.horizontal, 30)
                
                Spacer()
                
                // Action Buttons
                actionButtons
                    .padding(.horizontal, 30)
                    .padding(.bottom, 30)
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.tmOrange)
                }
            }
        }
    }
    
    @ViewBuilder
    private var statusBadge: some View {
        if user.isCloseFriend {
            Label("Close Friend", systemImage: "heart.fill")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.tmOrange)
                .cornerRadius(20)
        } else if user.isFriend {
            Label("Friend", systemImage: "person.fill.checkmark")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.green)
                .cornerRadius(20)
        }
    }
    
    @ViewBuilder
    private var actionButtons: some View {
        VStack(spacing: 12) {
            switch user.friendshipStatus {
            case .none:
                Button(action: sendFriendRequest) {
                    Label("Add Friend", systemImage: "person.badge.plus")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.tmOrange)
                        .cornerRadius(12)
                }
                
            case .pendingOutgoing:
                Button(action: cancelFriendRequest) {
                    Label("Cancel Request", systemImage: "xmark")
                        .font(.headline)
                        .foregroundColor(.tmOrange)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.tmOrange.opacity(0.1))
                        .cornerRadius(12)
                }
                
            case .pendingIncoming:
                HStack(spacing: 12) {
                    Button(action: declineFriendRequest) {
                        Text("Decline")
                            .font(.headline)
                            .foregroundColor(.gray)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.gray.opacity(0.15))
                            .cornerRadius(12)
                    }
                    
                    Button(action: acceptFriendRequest) {
                        Text("Accept")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.tmOrange)
                            .cornerRadius(12)
                    }
                }
                
            case .friends:
                // Close friend actions
                closeFriendButton
                
                Button(action: removeFriend) {
                    Label("Remove Friend", systemImage: "person.badge.minus")
                        .font(.subheadline)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(12)
                }
            }
        }
    }
    
    @ViewBuilder
    private var closeFriendButton: some View {
        switch user.closeFriendStatus {
        case .none:
            Button(action: sendCloseFriendRequest) {
                Label("Request Close Friend", systemImage: "heart")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.tmOrange)
                    .cornerRadius(12)
            }
            
        case .pendingOutgoing:
            Button(action: cancelCloseFriendRequest) {
                Label("Close Friend Requested", systemImage: "clock")
                    .font(.headline)
                    .foregroundColor(.tmOrange)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.tmOrange.opacity(0.1))
                    .cornerRadius(12)
            }
            
        case .pendingIncoming:
            HStack(spacing: 12) {
                Button(action: declineCloseFriendRequest) {
                    Text("Decline")
                        .font(.headline)
                        .foregroundColor(.gray)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.gray.opacity(0.15))
                        .cornerRadius(12)
                }
                
                Button(action: acceptCloseFriendRequest) {
                    Label("Accept", systemImage: "heart.fill")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.tmOrange)
                        .cornerRadius(12)
                }
            }
            
        case .closeFriends:
            Button(action: removeCloseFriend) {
                Label("Remove Close Friend", systemImage: "heart.slash")
                    .font(.headline)
                    .foregroundColor(.tmOrange)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.tmOrange.opacity(0.1))
                    .cornerRadius(12)
            }
        }
    }
    
    // MARK: - Actions
    private func sendFriendRequest() {
        user.friendshipStatus = .pendingOutgoing
    }
    
    private func cancelFriendRequest() {
        user.friendshipStatus = .none
    }
    
    private func acceptFriendRequest() {
        user.friendshipStatus = .friends
    }
    
    private func declineFriendRequest() {
        user.friendshipStatus = .none
    }
    
    private func removeFriend() {
        user.friendshipStatus = .none
        user.closeFriendStatus = .none
    }
    
    private func sendCloseFriendRequest() {
        user.closeFriendStatus = .pendingOutgoing
    }
    
    private func cancelCloseFriendRequest() {
        user.closeFriendStatus = .none
    }
    
    private func acceptCloseFriendRequest() {
        user.closeFriendStatus = .closeFriends
    }
    
    private func declineCloseFriendRequest() {
        user.closeFriendStatus = .none
    }
    
    private func removeCloseFriend() {
        user.closeFriendStatus = .none
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundColor(.gray)
            Text(value)
                .font(.title3)
                .fontWeight(.semibold)
        }
    }
}

struct InfoColumn: View {
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundColor(.gray)
            Text(value)
                .font(.headline)
        }
    }
}

#Preview {
    struct PreviewWrapper: View {
        @State var users = SampleData.users
        var body: some View {
            ProfileView(users: $users)
        }
    }
    return PreviewWrapper()
}
