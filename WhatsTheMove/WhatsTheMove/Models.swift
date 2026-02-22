//
//  Models.swift
//  TheMove
//

import Foundation

struct Bar: Identifiable {
    let id = UUID()
    let name: String
    let address: String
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
    var displayName: String
    var username: String
    var age: Int
    var college: String
}

// MARK: - Sample Data
struct SampleData {
    static let bars: [Bar] = [
        Bar(name: "Grey Lady", address: "77 Delancey St", matchPercentage: 92),
        Bar(name: "Brass Monkey", address: "55 Little W 12th St", matchPercentage: 87),
        Bar(name: "Phebes", address: "359 Bowery", matchPercentage: 81),
        Bar(name: "Kind Regards", address: "40 Ave B", matchPercentage: 76),
    ]
    
    static var users: [User] = [
        // Existing friends
        User(backendId: "1", username: "eva_m", displayName: "Eva Midura", age: 22, college: "NYU", friendshipStatus: .friends, closeFriendStatus: .closeFriends),
        User(backendId: "2", username: "clay_glov", displayName: "Clay Glovier", age: 23, college: "Columbia", friendshipStatus: .friends, closeFriendStatus: .none),
        User(backendId: "3", username: "max_steinart", displayName: "Max Steinart", age: 21, college: "Princeton", friendshipStatus: .friends, closeFriendStatus: .closeFriends),
        
        // Pending requests
        User(backendId: "4", username: "john_d", displayName: "John Doe", age: 24, college: "Cornell", friendshipStatus: .pendingOutgoing, closeFriendStatus: .none),
        User(backendId: "5", username: "jordan_k", displayName: "Jordan Kim", age: 22, college: "Penn", friendshipStatus: .pendingIncoming, closeFriendStatus: .none),
        
        // Close friend request pending
        User(backendId: "6", username: "sarah_l", displayName: "Sarah Lee", age: 23, college: "Brown", friendshipStatus: .friends, closeFriendStatus: .pendingIncoming),
        
        // Not friends yet (discoverable)
        User(backendId: "7", username: "mike_chen", displayName: "Mike Chen", age: 22, college: "Stanford", friendshipStatus: .none, closeFriendStatus: .none),
        User(backendId: "8", username: "alex_rivera", displayName: "Alex Rivera", age: 21, college: "MIT", friendshipStatus: .none, closeFriendStatus: .none),
    ]
    
    static var currentUserProfile = UserProfile(
        displayName: "Your Name",
        username: "username",
        age: 22,
        college: "Princeton"
    )
}
