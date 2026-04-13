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
    let industry: String?
    let neighborhood: String?
    // Close Friends Map — optional so a pre-Phase-1 cached response still
    // decodes. Treat nil as false at the mapping boundary (toUserProfile).
    let locationSharingEnabled: Bool?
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
    let industry: String?
    let neighborhood: String?
    let locationSharingEnabled: Bool?
}

struct SearchUsersResponse: Codable {
    let users: [APIUserWithStatus]
}

struct APIUserWithStatus: Codable {
    let id: String
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let friendshipStatus: String
    let closeFriendStatus: String
    // These are present when returned via /friends, absent from /users/search
    let friendshipId: String?
    let closeFriendshipId: String?
}

// MARK: - Friends

struct FriendsResponse: Codable {
    let friends: [APIUserWithStatus]
    let incomingRequests: [APIIncomingFriendRequest]
    let outgoingRequests: [APIOutgoingFriendRequest]
}

// Renamed from APIIncomingRequest to be unambiguous
struct APIIncomingFriendRequest: Codable {
    let id: String           // the other user's backend ID
    let friendshipId: String // FIXED: the Friendship record's ID
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let requestedAt: String
}

struct APIOutgoingFriendRequest: Codable {
    let id: String           // the other user's backend ID
    let friendshipId: String // FIXED: the Friendship record's ID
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
    let incomingRequests: [APIIncomingCloseFriendRequest]
    let outgoingRequests: [APIOutgoingCloseFriendRequest]
}

struct APICloseFriend: Codable {
    let id: String                 // other user's backend ID
    let closeFriendshipId: String  // FIXED: the CloseFriendship record's ID
    let handle: String
    let displayName: String
    let age: Int
    let college: String
}

struct APIIncomingCloseFriendRequest: Codable {
    let id: String                 // other user's backend ID
    let closeFriendshipId: String  // FIXED: the CloseFriendship record's ID
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let requestedAt: String
}

// MARK: - Close Friends Map
//
// Response from GET /api/close-friends/locations. Carries first/last name
// separately (unlike APICloseFriend which concatenates into displayName) so
// the map pin can render an initial without the split-by-space hack that
// CloseFriendBubble currently uses. `updatedAt` is ISO-8601 so the UI can
// format "last seen N min ago" and fade aging pins.

struct CloseFriendLocation: Codable, Identifiable {
    let userId: String
    let handle: String
    let firstName: String
    let lastName: String
    let latitude: Double
    let longitude: Double
    let updatedAt: String
    var id: String { userId }
}

struct CloseFriendsLocationResponse: Codable {
    let sharingEnabled: Bool
    let friends: [CloseFriendLocation]
}

struct APIOutgoingCloseFriendRequest: Codable {
    let id: String                 // other user's backend ID
    let closeFriendshipId: String  // FIXED: the CloseFriendship record's ID
    let handle: String
    let displayName: String
    let age: Int
    let college: String
    let requestedAt: String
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

struct APIVenue: Codable, Identifiable {
    let id: String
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
}

// MARK: - Recommendation response (Phase 9 scoring engine)
//
// The /venues/recommendations endpoint returns the full venue payload PLUS
// a scoring surface that drives the redesigned For You UI. All score fields
// live in [0, 1].

struct APIFriendAtVenue: Codable, Identifiable {
    let userId: String
    let handle: String
    let firstName: String
    var id: String { userId }
}

struct APIRecommendedVenue: Codable, Identifiable {
    let id: String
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

    let score: Double
    let socialScore: Double
    let crowdScore: Double
    let barfitScore: Double
    let distanceMiles: Double?
    let friendsHere: [APIFriendAtVenue]
    let friendsHereCount: Int
    let totalPeopleHere: Int
    let matchReasons: [String]
}

struct RecommendationsResponse: Codable {
    let venues: [APIRecommendedVenue]
}

// MARK: - Preferences

struct APIPreferences: Codable {
    let responses: [String: String]
    let createdAt: String
    let updatedAt: String
}

struct UpdatePreferencesRequest: Codable {
    let responses: [String: String]
}

// MARK: - Favorite Bars

struct APIFavoriteBar: Codable, Identifiable {
    let id: String
    let userId: String
    let venueId: String
    let rank: Int
    let createdAt: String
    let venue: APIVenue
}

struct FavoritesResponse: Codable {
    let favorites: [APIFavoriteBar]
}

struct FavoriteBarInput: Codable {
    let venueId: String
    let rank: Int
}

struct UpdateFavoritesRequest: Codable {
    let favorites: [FavoriteBarInput]
}

// MARK: - Presence

struct PresenceUpdateRequest: Codable {
    let latitude: Double
    let longitude: Double
}

struct CurrentVenue: Codable, Equatable {
    let venueId: String
    let name: String
    let enteredAt: String
}

struct CurrentVenueResponse: Codable {
    let currentVenue: CurrentVenue?
}

struct VenuePresenceUser: Codable, Identifiable {
    let userId: String
    let handle: String
    let firstName: String
    let enteredAt: String
    var id: String { userId }
}

struct VenuePresenceResponse: Codable {
    let users: [VenuePresenceUser]
    let count: Int
}

struct FriendPresenceVenue: Codable, Equatable {
    let venueId: String
    let name: String
    let latitude: Double
    let longitude: Double
}

struct FriendPresence: Codable, Identifiable, Equatable {
    let userId: String
    let handle: String
    let firstName: String
    let venue: FriendPresenceVenue
    var id: String { userId }
}

struct FriendsPresenceResponse: Codable {
    let friends: [FriendPresence]
}

// MARK: - Mapping Extensions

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

extension APICloseFriend {
    func toUser() -> User {
        User(
            backendId: id,
            username: handle,
            displayName: displayName,
            age: age,
            college: college,
            friendshipStatus: .friends,
            closeFriendStatus: .closeFriends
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
}

extension APIRecommendedVenue {
    func toDomain() -> RecommendedVenue {
        RecommendedVenue(
            id: id,
            name: name,
            address: address,
            neighborhood: neighborhood,
            latitude: latitude,
            longitude: longitude,
            rating: rating,
            totalRatings: totalRatings,
            priceLevel: priceLevel,
            types: types,
            phoneNumber: phoneNumber,
            website: website,
            openingHours: openingHours,
            score: score,
            socialScore: socialScore,
            crowdScore: crowdScore,
            barfitScore: barfitScore,
            distanceMiles: distanceMiles,
            friendsHere: friendsHere.map {
                FriendAtVenue(userId: $0.userId, handle: $0.handle, firstName: $0.firstName)
            },
            friendsHereCount: friendsHereCount,
            totalPeopleHere: totalPeopleHere,
            matchReasons: matchReasons
        )
    }
}

extension APIUser {
    func toUserProfile() -> UserProfile {
        UserProfile(
            id: id,
            displayName: "\(firstName) \(lastName)",
            username: handle,
            age: age,
            college: college,
            industry: industry,
            neighborhood: neighborhood,
            locationSharingEnabled: locationSharingEnabled ?? false
        )
    }
}
