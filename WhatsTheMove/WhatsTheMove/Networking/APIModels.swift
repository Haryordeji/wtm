//
//  APIModels.swift
//  WhatsTheMove
//
//  Models for API requests and responses
//

import Foundation

// MARK: - Authentication

struct RegisterRequest: Codable {
    let phoneNumber: String
    let password: String
    let handle: String
    let firstName: String
    let lastName: String
    let age: Int
    let college: String
}

struct LoginRequest: Codable {
    let phoneNumber: String
    let password: String
}

struct AuthResponse: Codable {
    let user: APIUser
    let token: String
}

struct APIUser: Codable {
    let id: String
    let phoneNumber: String
    let handle: String
    let firstName: String
    let lastName: String
    let age: Int
    let college: String
    let createdAt: String
    let updatedAt: String
}

// MARK: - User Profile

struct UpdateProfileRequest: Codable {
    let firstName: String?
    let lastName: String?
    let age: Int?
    let college: String?
    let handle: String?
}

struct SearchUsersResponse: Codable {
    let users: [APIUserWithStatus]
}

struct APIUserWithStatus: Codable {
    let id: String
    let friendshipId: String?
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let friendshipStatus: String
    let closeFriendStatus: String
}

// MARK: - Friends

struct FriendsResponse: Codable {
    let friends: [APIUserWithStatus]
    let incomingRequests: [APIIncomingRequest]
    let outgoingRequests: [APIOutgoingRequest]
}

struct APIIncomingRequest: Codable {
    let id: String
    let friendshipId: String
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let requestedAt: String
}

struct APIOutgoingRequest: Codable {
    let id: String
    let friendshipId: String
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let requestedAt: String
}

struct FriendRequestRequest: Codable {
    let userId: String
}

struct FriendRequestResponse: Codable {
    let message: String
    let friendship: APIFriendship?
}

struct APIFriendship: Codable {
    let id: String
    let requesterId: String
    let addresseeId: String
    let status: String
    let createdAt: String
}

struct FriendshipActionResponse: Codable {
    let message: String
    let friendship: APIFriendshipUpdate?
}

struct APIFriendshipUpdate: Codable {
    let id: String
    let status: String
    let updatedAt: String
}

// MARK: - Close Friends

struct CloseFriendsResponse: Codable {
    let closeFriends: [APICloseFriend]
    let incomingRequests: [APIIncomingRequest]
    let outgoingRequests: [APIOutgoingRequest]
}

struct APICloseFriend: Codable {
    let id: String
    let handle: String
    let displayName: String
    let age: Int
    let college: String
}

struct CloseFriendRequestResponse: Codable {
    let message: String
    let closeFriendship: APICloseFriendship?
}

struct APICloseFriendship: Codable {
    let id: String
    let requesterId: String
    let addresseeId: String
    let status: String
    let createdAt: String
}

// MARK: - Venues

struct VenuesResponse: Codable {
    let venues: [APIVenue]
}

struct APIVenue: Codable {
    let id: String
    let name: String
    let address: String
    let matchPercentage: Int
}

// MARK: - Helper Extensions

extension APIUserWithStatus {
    func toUser() -> User {
        User(
            backendId: id,
            username: handle,
            displayName: displayName,
            age: age,
            college: college,
            friendshipStatus: FriendshipStatus.from(apiString: friendshipStatus),
            closeFriendStatus: CloseFriendStatus.from(apiString: closeFriendStatus)
        )
    }
}

extension FriendshipStatus {
    static func from(apiString: String) -> FriendshipStatus {
        switch apiString {
        case "none": return .none
        case "pending_outgoing": return .pendingOutgoing
        case "pending_incoming": return .pendingIncoming
        case "friends": return .friends
        default: return .none
        }
    }
    
    func toAPIString() -> String {
        switch self {
        case .none: return "none"
        case .pendingOutgoing: return "pending_outgoing"
        case .pendingIncoming: return "pending_incoming"
        case .friends: return "friends"
        }
    }
}

extension CloseFriendStatus {
    static func from(apiString: String) -> CloseFriendStatus {
        switch apiString {
        case "none": return .none
        case "pending_outgoing": return .pendingOutgoing
        case "pending_incoming": return .pendingIncoming
        case "close_friends": return .closeFriends
        default: return .none
        }
    }
    
    func toAPIString() -> String {
        switch self {
        case .none: return "none"
        case .pendingOutgoing: return "pending_outgoing"
        case .pendingIncoming: return "pending_incoming"
        case .closeFriends: return "close_friends"
        }
    }
}

extension APIVenue {
    func toBar() -> Bar {
        Bar(name: name, address: address, matchPercentage: matchPercentage)
    }
}

extension APIUser {
    func toUserProfile() -> UserProfile {
        UserProfile(
            displayName: "\(firstName) \(lastName)",
            username: handle,
            age: age,
            college: college
        )
    }
}
