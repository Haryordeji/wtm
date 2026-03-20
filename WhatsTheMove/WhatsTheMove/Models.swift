//
//  Models.swift
//  TheMove
//

import Foundation

struct Bar: Identifiable {
    let id: String          // backend UUID — stable across refreshes
    let name: String
    let address: String
    let neighborhood: String?
    let latitude: Double
    let longitude: Double
    let rating: Double?
    let totalRatings: Int?
    let priceLevel: Int?
    let types: [String]
    let phoneNumber: String?
    let website: String?
    let openingHours: [String]?
    let matchPercentage: Int
}

// MARK: - Friendship Status
enum FriendshipStatus: Equatable {
    case none
    case pendingOutgoing  // You sent request, waiting for them
    case pendingIncoming  // They sent request, waiting for you
    case friends
}

// MARK: - Close Friend Status
enum CloseFriendStatus: Equatable {
    case none
    case pendingOutgoing
    case pendingIncoming
    case closeFriends
}

struct User: Identifiable {
    let id = UUID()
    let backendId: String
    let username: String
    let displayName: String
    let age: Int
    let college: String
    var friendshipStatus: FriendshipStatus
    var closeFriendStatus: CloseFriendStatus
    
    var isFriend: Bool {
        friendshipStatus == .friends
    }
    
    var isCloseFriend: Bool {
        closeFriendStatus == .closeFriends
    }
}

// MARK: - Current User Profile
struct UserProfile {
    var id: String
    var displayName: String
    var username: String
    var age: Int
    var college: String
}
