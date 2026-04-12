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
    var highSchool: String?
    var employer: String?
    var neighborhood: String?
}

// MARK: - Preference Catalog
// Mirror of `src/constants/preferences.ts` on the backend. The `id` strings must
// stay in lockstep with the server-side validator; the labels are display-only.

struct PreferenceOption: Identifiable, Hashable {
    let id: String
    let label: String
}

struct PreferenceQuestion: Identifiable {
    let id: String
    let prompt: String
    let options: [PreferenceOption]
}

enum PreferenceCatalog {
    static let questions: [PreferenceQuestion] = [
        PreferenceQuestion(id: "q1", prompt: "What kind of bar pulls you in?", options: [
            .init(id: "dive_bar",         label: "Dive bar"),
            .init(id: "cocktail_lounge",  label: "Cocktail lounge"),
            .init(id: "sports_bar",       label: "Sports bar"),
            .init(id: "rooftop",          label: "Rooftop"),
            .init(id: "wine_bar",         label: "Wine bar"),
        ]),
        PreferenceQuestion(id: "q2", prompt: "How loud do you like it?", options: [
            .init(id: "quiet",          label: "Quiet"),
            .init(id: "moderate_buzz",  label: "Moderate buzz"),
            .init(id: "loud",           label: "Loud"),
        ]),
        PreferenceQuestion(id: "q3", prompt: "How important is dancing?", options: [
            .init(id: "very",        label: "Very"),
            .init(id: "somewhat",    label: "Somewhat"),
            .init(id: "not_at_all",  label: "Not at all"),
        ]),
        PreferenceQuestion(id: "q4", prompt: "What's usually in your glass?", options: [
            .init(id: "beer",           label: "Beer"),
            .init(id: "cocktails",      label: "Cocktails"),
            .init(id: "wine",           label: "Wine"),
            .init(id: "shots",          label: "Shots"),
            .init(id: "non_alcoholic",  label: "Non-alcoholic"),
        ]),
        PreferenceQuestion(id: "q5", prompt: "When are you usually out?", options: [
            .init(id: "happy_hour",  label: "Happy hour"),
            .init(id: "8_to_10pm",   label: "8 – 10 pm"),
            .init(id: "late_night",  label: "Late night"),
        ]),
        PreferenceQuestion(id: "q6", prompt: "How crowded do you want it?", options: [
            .init(id: "intimate",  label: "Intimate"),
            .init(id: "medium",    label: "Medium"),
            .init(id: "packed",    label: "Packed"),
        ]),
        PreferenceQuestion(id: "q7", prompt: "What kind of music?", options: [
            .init(id: "dj_electronic",     label: "DJ / electronic"),
            .init(id: "live_band",         label: "Live band"),
            .init(id: "jukebox_playlist",  label: "Jukebox / playlist"),
            .init(id: "no_music",          label: "No music"),
        ]),
        PreferenceQuestion(id: "q8", prompt: "How important is food?", options: [
            .init(id: "must_have",     label: "Must have"),
            .init(id: "nice_to_have",  label: "Nice to have"),
            .init(id: "dont_care",     label: "Don't care"),
        ]),
        PreferenceQuestion(id: "q9", prompt: "How far will you travel?", options: [
            .init(id: "walking_distance",  label: "Walking distance"),
            .init(id: "short_ride",        label: "Short ride"),
            .init(id: "anywhere",          label: "Anywhere"),
        ]),
        PreferenceQuestion(id: "q10", prompt: "How important is outdoor space?", options: [
            .init(id: "essential",     label: "Essential"),
            .init(id: "nice_to_have",  label: "Nice to have"),
            .init(id: "prefer_none",   label: "Prefer none"),
        ]),
    ]
}
