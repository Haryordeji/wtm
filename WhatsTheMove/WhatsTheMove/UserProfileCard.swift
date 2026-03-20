//  UserProfileCard.swift
//  WhatsTheMove
//
//  User profile card with API integration for friendship actions
//

import SwiftUI

struct UserProfileCard: View {
    @Binding var user: User
    var friendshipId: String?
    var closeFriendshipId: String?
    var onFriendshipChange: () -> Void
    
    @State private var isLoading = false
    @State private var errorMessage: String?
    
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
                
                // Error Message
                if let error = errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                
                Spacer()
                
                // Action Buttons
                if isLoading {
                    ProgressView()
                        .padding(.bottom, 30)
                } else {
                    actionButtons
                        .padding(.horizontal, 30)
                        .padding(.bottom, 30)
                        .disabled(isLoading)
                }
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
        Task {
            await performAction {
                let response = try await APIClient.shared.sendFriendRequest(userId: user.backendId)
                user.friendshipStatus = .pendingOutgoing
                if let friendship = response.friendship {
                    // Store friendship ID for later use
                    print("Friendship ID: \(friendship.id)")
                }
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func cancelFriendRequest() {
        guard let fId = friendshipId else { return }
        Task {
            await performAction {
                try await APIClient.shared.deleteFriendship(friendshipId: fId)
                user.friendshipStatus = .none
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func acceptFriendRequest() {
        guard let fId = friendshipId else { return }
        Task {
            await performAction {
                _ = try await APIClient.shared.acceptFriendRequest(friendshipId: fId)
                user.friendshipStatus = .friends
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func declineFriendRequest() {
        guard let fId = friendshipId else { return }
        Task {
            await performAction {
                try await APIClient.shared.deleteFriendship(friendshipId: fId)
                user.friendshipStatus = .none
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func removeFriend() {
        guard let fId = friendshipId else { return }
        Task {
            await performAction {
                try await APIClient.shared.deleteFriendship(friendshipId: fId)
                user.friendshipStatus = .none
                user.closeFriendStatus = .none
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func sendCloseFriendRequest() {
        Task {
            await performAction {
                let response = try await APIClient.shared.sendCloseFriendRequest(userId: user.backendId)
                user.closeFriendStatus = .pendingOutgoing
                if let closeFriendship = response.closeFriendship {
                    print("Close Friendship ID: \(closeFriendship.id)")
                }
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func cancelCloseFriendRequest() {
        guard let cfId = closeFriendshipId else { return }
        Task {
            await performAction {
                try await APIClient.shared.deleteCloseFriendship(closeFriendshipId: cfId)
                user.closeFriendStatus = .none
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func acceptCloseFriendRequest() {
        guard let cfId = closeFriendshipId else { return }
        Task {
            await performAction {
                _ = try await APIClient.shared.acceptCloseFriendRequest(closeFriendshipId: cfId)
                user.closeFriendStatus = .closeFriends
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func declineCloseFriendRequest() {
        guard let cfId = closeFriendshipId else { return }
        Task {
            await performAction {
                try await APIClient.shared.deleteCloseFriendship(closeFriendshipId: cfId)
                user.closeFriendStatus = .none
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    private func removeCloseFriend() {
        guard let cfId = closeFriendshipId else { return }
        Task {
            await performAction {
                try await APIClient.shared.deleteCloseFriendship(closeFriendshipId: cfId)
                user.closeFriendStatus = .none
                onFriendshipChange()
                dismiss()
            }
        }
    }
    
    // MARK: - Helper
    
    @MainActor
    private func performAction(_ action: @escaping () async throws -> Void) async {
        isLoading = true
        errorMessage = nil
        
        do {
            try await action()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
        
        isLoading = false
    }
}

// MARK: - Info Components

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
        @State var user = User(
            backendId: "10",
            username: "johndoe",
            displayName: "John Doe",
            age: 22,
            college: "Princeton",
            friendshipStatus: .none,
            closeFriendStatus: .none
        )
        
        var body: some View {
            UserProfileCard(
                user: $user,
                friendshipId: nil,
                closeFriendshipId: nil,
                onFriendshipChange: {}
            )
        }
    }
    return PreviewWrapper()
}
