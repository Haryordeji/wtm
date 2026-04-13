//
//  Models.swift
//  TheMove
//

import Foundation
import SwiftUI

// MARK: - Recommended Venue (domain model for the For You tab)
//
// Produced by mapping `APIRecommendedVenue.toDomain()`. Carries the full
// Phase 9 scoring surface (component breakdown, friends present, match
// reasons) so the redesigned RecommendationView can render badges, pins,
// and the detail sheet without re-fetching.

struct FriendAtVenue: Identifiable, Hashable {
    let userId: String
    let handle: String
    let firstName: String
    var id: String { userId }
}

enum ScoreTier {
    case high, medium, low

    /// Absolute thresholds against the theoretical score range [0, 1].
    /// A user with no friends/presence but good barfit tops out around 0.10,
    /// so `.low` covers cold-start cases where the ranking is essentially
    /// tie-broken by taste alone. `.medium` marks real crowd/barfit signal,
    /// `.high` means friends or strong demographic affinity are lighting up.
    static func forScore(_ score: Double) -> ScoreTier {
        if score >= 0.40 { return .high }
        if score >= 0.15 { return .medium }
        return .low
    }

    var pinColor: Color {
        switch self {
        case .high:   return Color(red: 0.30, green: 0.75, blue: 0.40)  // green
        case .medium: return Color(red: 0.95, green: 0.75, blue: 0.25)  // yellow
        case .low:    return Color(red: 0.60, green: 0.60, blue: 0.62)  // gray
        }
    }
}

struct RecommendedVenue: Identifiable, Hashable {
    let id: String              // backend venue UUID — stable across refreshes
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

    // Phase 9 scoring surface — all in [0, 1]
    let score: Double
    let socialScore: Double
    let crowdScore: Double
    let barfitScore: Double

    let distanceMiles: Double?
    let friendsHere: [FriendAtVenue]
    let friendsHereCount: Int
    let totalPeopleHere: Int
    let matchReasons: [String]

    var tier: ScoreTier { ScoreTier.forScore(score) }

    /// Rendered as "0.4 mi" / "1.2 mi". Nil when the user's coords were
    /// unavailable at request time.
    var distanceLabel: String? {
        guard let miles = distanceMiles else { return nil }
        if miles < 0.1 { return "<0.1 mi" }
        return String(format: "%.1f mi", miles)
    }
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
    var industry: String?
    var neighborhood: String?
    // Close Friends Map — all-or-nothing toggle. Defaults to false at the
    // APIUser → UserProfile boundary if the server payload is missing it.
    var locationSharingEnabled: Bool = false
}

// MARK: - Demographics Catalog
// Mirrors `src/constants/demographics.ts` on the backend. Ids are the on-wire
// values; labels are display-only. Keep the id strings in lockstep with the
// server-side validator — reordering labels is fine, renaming ids is a
// breaking change.

struct DemographicOption: Identifiable, Hashable {
    let id: String
    let label: String
}

enum DemographicsCatalog {
    static let industries: [DemographicOption] = [
        .init(id: "finance",             label: "Finance"),
        .init(id: "tech",                label: "Tech"),
        .init(id: "law",                 label: "Law"),
        .init(id: "consulting",          label: "Consulting"),
        .init(id: "healthcare",          label: "Healthcare"),
        .init(id: "media",               label: "Media"),
        .init(id: "marketing_pr",        label: "Marketing / PR"),
        .init(id: "real_estate",         label: "Real Estate"),
        .init(id: "education",           label: "Education"),
        .init(id: "nonprofit",           label: "Nonprofit"),
        .init(id: "government",          label: "Government"),
        .init(id: "arts_entertainment",  label: "Arts & Entertainment"),
        .init(id: "hospitality",         label: "Hospitality"),
        .init(id: "grad_school",         label: "Grad school"),
        .init(id: "student",             label: "Student"),
        .init(id: "other",               label: "Other"),
    ]

    static let nycNeighborhoods: [DemographicOption] = [
        .init(id: "west_village",        label: "West Village"),
        .init(id: "east_village",        label: "East Village"),
        .init(id: "greenwich_village",   label: "Greenwich Village"),
        .init(id: "lower_east_side",     label: "Lower East Side"),
        .init(id: "soho",                label: "SoHo"),
        .init(id: "tribeca",             label: "Tribeca"),
        .init(id: "chelsea",             label: "Chelsea"),
        .init(id: "flatiron",            label: "Flatiron"),
        .init(id: "gramercy",            label: "Gramercy"),
        .init(id: "midtown",             label: "Midtown"),
        .init(id: "upper_east_side",     label: "Upper East Side"),
        .init(id: "upper_west_side",     label: "Upper West Side"),
        .init(id: "harlem",              label: "Harlem"),
        .init(id: "financial_district",  label: "Financial District"),
        .init(id: "williamsburg",        label: "Williamsburg"),
        .init(id: "greenpoint",          label: "Greenpoint"),
        .init(id: "bushwick",            label: "Bushwick"),
        .init(id: "park_slope",          label: "Park Slope"),
        .init(id: "dumbo",               label: "DUMBO"),
        .init(id: "bed_stuy",            label: "Bed-Stuy"),
        .init(id: "long_island_city",    label: "Long Island City"),
        .init(id: "astoria",             label: "Astoria"),
        .init(id: "other",               label: "Other"),
    ]

    static func industryLabel(for id: String?) -> String? {
        guard let id else { return nil }
        return industries.first(where: { $0.id == id })?.label
    }

    static func neighborhoodLabel(for id: String?) -> String? {
        guard let id else { return nil }
        return nycNeighborhoods.first(where: { $0.id == id })?.label
    }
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
