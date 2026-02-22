//
//  ProfileView.swift
//  WhatsTheMove
//
//  Updated ProfileView with real API integration
//

import SwiftUI

struct ProfileView: View {
    @State private var users: [User] = []
    @State private var currentProfile: UserProfile?
    @State private var selectedUser: User? = nil
    @State private var showingUserDetail = false
    @State private var showingSearch = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    
    // Friendship tracking
    @State private var friendshipIdMap: [String: String] = [:] // userId -> friendshipId
    @State private var closeFriendshipIdMap: [String: String] = [:] // userId -> closeFriendshipId
    
    @Environment(AuthenticationManager.self) private var authManager
    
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
            ZStack {
                if isLoading && users.isEmpty {
                    ProgressView("Loading...")
                } else {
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
                        .padding(.top)
                    }
                }
            }
            .navigationTitle("Profile")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { showingSearch = true }) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.tmOrange)
                    }
                }
                
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: logout) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .foregroundColor(.tmOrange)
                    }
                }
            }
            .sheet(isPresented: $showingSearch) {
                UserSearchView(
                    friendshipIdMap: $friendshipIdMap,
                    closeFriendshipIdMap: $closeFriendshipIdMap
                )
            }
            .sheet(item: $selectedUser) { user in
                if let index = users.firstIndex(where: { $0.id == user.id }) {
                    UserProfileCard(
                        user: $users[index],
                        friendshipId: friendshipIdMap[user.id.uuidString],
                        closeFriendshipId: closeFriendshipIdMap[user.id.uuidString],
                        onFriendshipChange: {
                            Task {
                                await fetchFriends()
                            }
                        }
                    )
                }
            }
            .task {
                print("ProfileView .task fired")
                await loadData()
            }
            .refreshable {
                await loadData()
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
            
            if let profile = currentProfile ?? authManager.currentUser {
                Text(profile.displayName)
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("@\(profile.username)")
                    .font(.subheadline)
                    .foregroundColor(.gray)
                
                HStack(spacing: 30) {
                    VStack(spacing: 4) {
                        Text("\(profile.age)")
                            .font(.headline)
                        Text("Age")
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                    
                    VStack(spacing: 4) {
                        Text(profile.college)
                            .font(.headline)
                        Text("College")
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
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
    
    // MARK: - API Calls
    
    @MainActor
    private func loadData() async {
        currentProfile = authManager.currentUser
        await fetchFriends()
    }
    
    @MainActor
    private func fetchFriends() async {
        isLoading = true
        errorMessage = nil
        
        do {
            let response = try await APIClient.shared.getFriends()
            
            // Convert API users to User models and build ID maps
            var newUsers: [User] = []
            var newFriendshipIdMap: [String: String] = [:]
            var newCloseFriendshipIdMap: [String: String] = [:]
            
            // Friends (accepted)
            for apiUser in response.friends {
                let user = apiUser.toUser()
                newUsers.append(user)
                if let fId = apiUser.friendshipId {
                    newFriendshipIdMap[user.backendId] = fId
                }
            }
            
            // Incoming requests
            for request in response.incomingRequests {
                let user = User(
                    backendId: request.id,
                    username: request.handle,
                    displayName: request.displayName,
                    age: request.age,
                    college: request.college,
                    friendshipStatus: .pendingIncoming,
                    closeFriendStatus: .none
                )
                newUsers.append(user)
                newFriendshipIdMap[user.backendId] = request.friendshipId
            }
            
            // Outgoing requests
            for request in response.outgoingRequests {
                let user = User(
                    backendId: request.id,
                    username: request.handle,
                    displayName: request.displayName,
                    age: request.age,
                    college: request.college,
                    friendshipStatus: .pendingOutgoing,
                    closeFriendStatus: .none
                )
                newUsers.append(user)
                newFriendshipIdMap[user.id.uuidString] = request.friendshipId
            }
            
            users = newUsers
            friendshipIdMap = newFriendshipIdMap
            closeFriendshipIdMap = newCloseFriendshipIdMap
            
        } catch {
            errorMessage = error.localizedDescription
            print("Failed to fetch friends: \(error)")
        }
        
        isLoading = false
    }
    
    private func acceptFriendRequest(_ user: User) {
        guard let friendshipId = friendshipIdMap[user.backendId] else {
            print("No friendshipId found for user: \(user.displayName)")
            return
        }
        
        Task {
            do {
                _ = try await APIClient.shared.acceptFriendRequest(friendshipId: friendshipId)
                await fetchFriends()
            } catch {
                errorMessage = error.localizedDescription
                print("Failed to accept friend request: \(error)")
            }
        }
    }
    
    private func declineFriendRequest(_ user: User) {
        guard let friendshipId = friendshipIdMap[user.backendId] else {
            print("No friendshipId found for user: \(user.displayName)")
            return
        }
        
        Task {
            do {
                try await APIClient.shared.deleteFriendship(friendshipId: friendshipId)
                await fetchFriends()
            } catch {
                errorMessage = error.localizedDescription
                print("Failed to decline friend request: \(error)")
            }
        }
    }
    
    private func acceptCloseFriendRequest(_ user: User) {
        guard let closeFriendshipId = closeFriendshipIdMap[user.id.uuidString] else {
            print("No closeFriendshipId found for user: \(user.displayName)")
            return
        }
        
        Task {
            do {
                _ = try await APIClient.shared.acceptCloseFriendRequest(closeFriendshipId: closeFriendshipId)
                await fetchFriends()
            } catch {
                errorMessage = error.localizedDescription
                print("Failed to accept close friend request: \(error)")
            }
        }
    }

    
    private func declineCloseFriendRequest(_ user: User) {
        guard let closeFriendshipId = closeFriendshipIdMap[user.id.uuidString] else {
            print("No closeFriendshipId found for user: \(user.displayName)")
            return
        }
        
        Task {
            do {
                try await APIClient.shared.deleteCloseFriendship(closeFriendshipId: closeFriendshipId)
                await fetchFriends()
            } catch {
                errorMessage = error.localizedDescription
                print("Failed to decline close friend request: \(error)")
            }
        }
    }
    
    private func logout() {
        authManager.logout()
    }
}

// MARK: - FriendRow Component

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

// MARK: - RequestType Enum

enum RequestType {
    case friend
    case closeFriend
}

// MARK: - Request Row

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

#Preview {
    ProfileView()
        .environment(AuthenticationManager.shared)
}
