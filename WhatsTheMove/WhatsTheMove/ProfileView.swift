//
//  ProfileView.swift
//  WhatsTheMove
//

import SwiftUI

struct ProfileView: View {
    @State private var users: [User] = []
    @State private var currentProfile: UserProfile?
    @State private var selectedUser: User? = nil
    @State private var showingSearch = false
    @State private var showingQR = false
    @State private var showingEditProfile = false
    @State private var showingCompletion = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var actionInFlight: String? = nil

    // Both maps keyed by backendId (the other user's UUID from the DB)
    @State private var friendshipIdMap: [String: String] = [:]       // backendId → friendshipId
    @State private var closeFriendshipIdMap: [String: String] = [:]  // backendId → closeFriendshipId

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

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                if isLoading && users.isEmpty {
                    ProgressView("Loading...")
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            if let msg = errorMessage {
                                Text(msg)
                                    .font(.footnote)
                                    .foregroundColor(.white)
                                    .multilineTextAlignment(.center)
                                    .padding(10)
                                    .frame(maxWidth: .infinity)
                                    .background(Color.red.opacity(0.85))
                                    .cornerRadius(8)
                                    .padding(.horizontal)
                                    .onTapGesture { errorMessage = nil }
                            }

                            profileHeader

                            Button(action: { showingEditProfile = true }) {
                                Text("Edit Profile")
                                    .font(.headline)
                                    .foregroundColor(.tmOrange)
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Color.tmOrange.opacity(0.1))
                                    .cornerRadius(12)
                            }
                            .padding(.horizontal, 40)
                            .sheet(isPresented: $showingEditProfile) {
                                EditProfileView()
                            }

                            if authManager.preferencesCompleted == false {
                                Button(action: { showingCompletion = true }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "sparkles")
                                        Text("Complete Profile")
                                    }
                                    .font(.headline)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Color.tmOrange)
                                    .cornerRadius(12)
                                }
                                .padding(.horizontal, 40)
                                .fullScreenCover(isPresented: $showingCompletion) {
                                    ProfileCompletionView()
                                        .environment(authManager)
                                }
                            }

                            if hasIncomingRequests {
                                requestsSection
                            }

                            friendsSection
                        }
                        .padding(.top)
                    }
                }
            }
            .navigationTitle("Profile")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 8) {
                        if isLoading {
                            ProgressView()
                                .scaleEffect(0.75)
                        }
                        Button(action: { showingQR = true }) {
                            Image(systemName: "qrcode")
                                .foregroundColor(.tmOrange)
                        }
                        Button(action: { showingSearch = true }) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.tmOrange)
                        }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: logout) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .foregroundColor(.tmOrange)
                    }
                }
            }
            .sheet(isPresented: $showingQR) {
                QRCodeSheet()
                    .environment(authManager)
            }
            .sheet(isPresented: $showingSearch, onDismiss: {
                Task { await loadData() }
            }) {
                UserSearchView(
                    friendshipIdMap: $friendshipIdMap,
                    closeFriendshipIdMap: $closeFriendshipIdMap
                )
            }
            .sheet(item: $selectedUser) { user in
                if let index = users.firstIndex(where: { $0.id == user.id }) {
                    UserProfileCard(
                        user: $users[index],
                        friendshipId: friendshipIdMap[user.backendId],
                        closeFriendshipId: closeFriendshipIdMap[user.backendId],
                        onFriendshipChange: {
                            Task { await loadData() }
                        }
                    )
                }
            }
            .task {
                await loadData()
            }
            .refreshable {
                await loadData()
            }
        }
    }

    // MARK: - Profile Header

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

    // MARK: - Requests Section

    private var requestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Requests")
                .font(.title3)
                .fontWeight(.bold)
                .padding(.horizontal)

            VStack(spacing: 0) {
                ForEach(incomingFriendRequests) { user in
                    RequestRow(
                        user: user,
                        requestType: .friend,
                        onAccept: { acceptFriendRequest(user) },
                        onDecline: { declineFriendRequest(user) },
                        isDisabled: actionInFlight != nil
                    )
                    Divider().padding(.leading, 70)
                }

                ForEach(incomingCloseFriendRequests) { user in
                    RequestRow(
                        user: user,
                        requestType: .closeFriend,
                        onAccept: { acceptCloseFriendRequest(user) },
                        onDecline: { declineCloseFriendRequest(user) },
                        isDisabled: actionInFlight != nil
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

    // MARK: - Friends Section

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
                        FriendRow(user: user) { selectedUser = user }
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

    // MARK: - Data Loading

    @MainActor
    private func loadData() async {
        isLoading = true
        errorMessage = nil
        currentProfile = authManager.currentUser

        do {
            // Fire both requests in parallel
            async let friendsResp = APIClient.shared.getFriends()
            async let closeResp   = APIClient.shared.getCloseFriends()

            let (friends, close) = try await (friendsResp, closeResp)

            // Build all maps + user array in local vars first, then assign once
            var newUsers: [User] = []
            var newFriendshipIdMap: [String: String] = [:]
            var newCloseFriendshipIdMap: [String: String] = [:]

            // Accepted friends
            for apiUser in friends.friends {
                let user = apiUser.toUser()
                newUsers.append(user)
                if let fId = apiUser.friendshipId { newFriendshipIdMap[user.backendId] = fId }
            }

            // Incoming friend requests
            for request in friends.incomingRequests {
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

            // Outgoing friend requests
            for request in friends.outgoingRequests {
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
                newFriendshipIdMap[user.backendId] = request.friendshipId
            }

            // Overlay close-friend status
            for cf in close.closeFriends {
                newCloseFriendshipIdMap[cf.id] = cf.closeFriendshipId
                if let idx = newUsers.firstIndex(where: { $0.backendId == cf.id }) {
                    newUsers[idx].closeFriendStatus = .closeFriends
                }
            }
            for request in close.incomingRequests {
                newCloseFriendshipIdMap[request.id] = request.closeFriendshipId
                if let idx = newUsers.firstIndex(where: { $0.backendId == request.id }) {
                    newUsers[idx].closeFriendStatus = .pendingIncoming
                }
            }
            for request in close.outgoingRequests {
                newCloseFriendshipIdMap[request.id] = request.closeFriendshipId
                if let idx = newUsers.firstIndex(where: { $0.backendId == request.id }) {
                    newUsers[idx].closeFriendStatus = .pendingOutgoing
                }
            }

            // Single state commit — one view update instead of four
            users                = newUsers
            friendshipIdMap      = newFriendshipIdMap
            closeFriendshipIdMap = newCloseFriendshipIdMap

        } catch is CancellationError {
            // Task was cancelled during a concurrent refresh — not an error worth surfacing
        } catch {
            errorMessage = error.localizedDescription
            print("Failed to load data: \(error)")
        }

        isLoading = false
    }

    // MARK: - Friend Actions

    private func acceptFriendRequest(_ user: User) {
        guard let friendshipId = friendshipIdMap[user.backendId] else {
            print("No friendshipId for \(user.displayName)")
            return
        }
        Task {
            actionInFlight = user.backendId
            do {
                _ = try await APIClient.shared.acceptFriendRequest(friendshipId: friendshipId)
                await loadData()
            } catch {
                errorMessage = error.localizedDescription
            }
            actionInFlight = nil
        }
    }

    private func declineFriendRequest(_ user: User) {
        guard let friendshipId = friendshipIdMap[user.backendId] else { return }
        Task {
            actionInFlight = user.backendId
            do {
                try await APIClient.shared.deleteFriendship(friendshipId: friendshipId)
                await loadData()
            } catch {
                errorMessage = error.localizedDescription
            }
            actionInFlight = nil
        }
    }

    // MARK: - Close Friend Actions

    private func acceptCloseFriendRequest(_ user: User) {
        guard let closeFriendshipId = closeFriendshipIdMap[user.backendId] else {
            print("No closeFriendshipId for \(user.displayName)")
            return
        }
        Task {
            actionInFlight = user.backendId
            do {
                _ = try await APIClient.shared.acceptCloseFriendRequest(closeFriendshipId: closeFriendshipId)
                await loadData()
            } catch {
                errorMessage = error.localizedDescription
            }
            actionInFlight = nil
        }
    }

    private func declineCloseFriendRequest(_ user: User) {
        guard let closeFriendshipId = closeFriendshipIdMap[user.backendId] else {
            return
        }
        Task {
            actionInFlight = user.backendId
            do {
                try await APIClient.shared.deleteCloseFriendship(closeFriendshipId: closeFriendshipId)
                await loadData()
            } catch {
                errorMessage = error.localizedDescription
            }
            actionInFlight = nil
        }
    }

    private func logout() {
        authManager.logout()
    }
}

// MARK: - FriendRow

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

// MARK: - RequestType

enum RequestType {
    case friend
    case closeFriend
}

// MARK: - RequestRow

struct RequestRow: View {
    let user: User
    let requestType: RequestType
    let onAccept: () -> Void
    let onDecline: () -> Void
    var isDisabled: Bool = false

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
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.5 : 1)

                Button(action: onAccept) {
                    Image(systemName: "checkmark")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.tmOrange)
                        .clipShape(Circle())
                }
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.5 : 1)
            }
        }
        .padding()
    }
}

#Preview {
    ProfileView()
        .environment(AuthenticationManager.shared)
}
