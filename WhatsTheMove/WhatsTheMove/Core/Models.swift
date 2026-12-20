//
//  Models.swift
//  WhatsTheMove
//
//  Types decoded from the API. Field names match the JSON exactly.
//

import Foundation
import CoreLocation

// MARK: - People

/// Just enough to name someone in a reason or an avatar.
struct PersonRef: Codable, Hashable, Identifiable {
    let id: String
    let firstName: String
}

struct Person: Codable, Hashable, Identifiable {
    let id: String
    let handle: String
    let firstName: String
    let lastName: String

    var fullName: String { "\(firstName) \(lastName)" }
}

enum ActivityVisibility: String, Codable, CaseIterable {
    case friends
    case onlyMe = "private"
}

struct Me: Codable, Equatable {
    let id: String
    let handle: String
    var firstName: String
    var lastName: String
    var vibes: [String]
    var activityVisibility: ActivityVisibility
    var onboarded: Bool
    var savedCount: Int
    var beenCount: Int
}

struct MeResponse: Codable { let user: Me }

struct AuthResponse: Codable {
    let token: String
    let user: Me
}

enum Relationship: String, Codable {
    case me = "self"
    case friends
    case requestSent = "request_sent"
    case requestReceived = "request_received"
    case none
    case blocked
}

// MARK: - Venues

struct Venue: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let category: String
    let categoryLabel: String
    let neighborhood: String?
    let address: String?
    let latitude: Double
    let longitude: Double
    // Detail only
    let borough: String?
    let website: String?
    let phone: String?
    let features: [String]?

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    /// "Wine bar · East Village". A plain "Bar" is left out when there's a
    /// neighborhood to show: most places are bars, so it says nothing.
    var kindAndPlace: String {
        let kind = category == "bar" && neighborhood != nil ? nil : categoryLabel
        return [kind, neighborhood].compactMap { $0 }.joined(separator: " · ")
    }
}

struct HoursStatus: Codable, Hashable {
    enum State: String, Codable {
        case open
        case closingSoon = "closing_soon"
        case opensLater = "opens_later"
        case closed
        case unknown
    }

    let state: State
    let label: String?
    let minutesUntilChange: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        state = (try? container.decode(State.self, forKey: .state)) ?? .unknown
        label = try container.decodeIfPresent(String.self, forKey: .label)
        minutesUntilChange = try container.decodeIfPresent(Int.self, forKey: .minutesUntilChange)
    }

    /// Never claims a place is open when we don't know.
    var text: String {
        if let label { return label }
        return state == .unknown ? "Hours unknown" : ""
    }
}

struct Reason: Codable, Hashable {
    let kind: String
    let text: String
    /// The vibe a taste or crowd reason is about ("wine"), for its icon.
    var vibe: String? = nil

    /// SF Symbol for the reason: what it's about, not a generic sparkle.
    var symbol: String {
        if kind.hasPrefix("feature_") { return Self.symbol(forVibe: String(kind.dropFirst("feature_".count))) }
        switch kind {
        case "friends_going", "own_planned": return "person.fill.checkmark"
        case "distance": return "figure.walk"
        case "friends_loved", "own_loved": return "heart.fill"
        case "friends_saved", "own_saved": return "bookmark.fill"
        case "similar": return "person.2.fill"
        case "circle", "fits_everyone": return "person.3.fill"
        case "groups": return "person.3.sequence.fill"
        case "taste", "crowd": return vibe.map(Self.symbol(forVibe:)) ?? "checkmark.circle.fill"
        case "popular": return "flame.fill"
        case "context": return "moon.stars.fill"
        case "hours": return "clock.fill"
        default: return "checkmark.circle.fill"
        }
    }

    static func symbol(forVibe key: String) -> String {
        switch key {
        case "cocktails", "wine": return "wineglass.fill"
        case "beer", "pub", "dive": return "mug.fill"
        case "dancing": return "figure.dance"
        case "live_music": return "music.note"
        case "outdoor": return "sun.max.fill"
        case "sports": return "sportscourt.fill"
        case "karaoke": return "music.mic"
        case "games": return "target"
        case "lgbtq": return "heart.circle.fill"
        case "late_night": return "moon.stars.fill"
        default: return "checkmark.circle.fill"
        }
    }

    var isSocial: Bool { kind.hasPrefix("friends_") || kind == "circle" }
    /// About you or your friends, not just facts about the place.
    var isPersonal: Bool { isSocial || kind.hasPrefix("own_") || kind == "similar" || kind == "taste" }
}

struct VenueSocial: Codable, Hashable {
    let going: [PersonRef]
    let loved: [PersonRef]
    let liked: [PersonRef]
    let saved: [PersonRef]
    let circleCount: Int?

    /// Everyone named, each once, most committed first.
    var people: [PersonRef] {
        var seen = Set<String>()
        return (going + loved + liked + saved).filter { seen.insert($0.id).inserted }
    }

    /// The friends a friend reason is about, so the faces beside it match its
    /// words. The "loved" reason names those who liked it when nobody loved it.
    func named(by reason: Reason) -> [PersonRef] {
        switch reason.kind {
        case "friends_going": return going
        case "friends_loved": return loved.isEmpty ? liked : loved
        case "friends_saved": return saved
        default: return []
        }
    }
}

enum Rating: String, Codable, CaseIterable, Identifiable {
    case loved, liked, meh
    var id: String { rawValue }

    var title: String {
        switch self {
        case .loved: return "Loved it"
        case .liked: return "Liked it"
        case .meh: return "Meh"
        }
    }

    var symbol: String {
        switch self {
        case .loved: return "heart.fill"
        case .liked: return "hand.thumbsup.fill"
        case .meh: return "hand.thumbsdown.fill"
        }
    }
}

struct ViewerState: Codable, Hashable {
    var saved: Bool
    var rating: Rating?
    var planned: Bool
    var dismissed: Bool?
    var planId: String?
    /// Your own tags for this place; only the venue page sends them.
    var tags: [String]?
}

/// One recommendation: a place, and why.
struct Pick: Codable, Hashable, Identifiable {
    let venue: Venue
    let distanceMeters: Int?
    let walkMinutes: Int?
    let hours: HoursStatus
    let reasons: [Reason]
    let social: VenueSocial
    var viewer: ViewerState

    var id: String { venue.id }
}

struct Anchor: Codable, Hashable {
    let kind: String
    let label: String
    let latitude: Double?
    let longitude: Double?
    let outsideServiceArea: Bool?

    /// Where walk times are measured from: you (rounded) or an area's center.
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return .init(latitude: latitude, longitude: longitude)
    }
}

struct PicksResponse: Codable {
    let requestId: String?
    let anchor: Anchor
    var items: [Pick]
    /// Vibe chips with enough matching places here tonight. Only on unfiltered requests.
    var availableVibes: [String]?
    /// "live" while the night is under way; "ahead" before it starts (4am to 4pm),
    /// when the list includes places that open later tonight.
    var phase: String?
    /// One line explaining an "ahead" list, or nil.
    var notice: String?

    var isEveningAhead: Bool { phase == "ahead" }
}

struct ScheduleDay: Codable, Hashable {
    let day: String
    let text: String
}

struct TagCount: Codable, Hashable, Identifiable {
    let key: String
    let label: String
    let count: Int
    var id: String { key }
}

struct VenueDetail: Codable {
    let venue: Venue
    let hours: HoursStatus
    /// Whether you could still go tonight (nil: hours unknown). False means another night.
    var openTonight: Bool?
    let schedule: [ScheduleDay]?
    let distanceMeters: Int?
    let walkMinutes: Int?
    let reasons: [Reason]
    let social: VenueSocial
    var viewer: ViewerState
    let tags: [TagCount]
    let attribution: String
}

struct VenueSearchResult: Codable, Hashable, Identifiable {
    let venue: Venue
    let distanceMeters: Int?
    let walkMinutes: Int?
    let hours: HoursStatus
    var id: String { venue.id }
}

struct VenueSearchResponse: Codable { let venues: [VenueSearchResult] }

// MARK: - Your lists

struct SavedEntry: Codable, Hashable, Identifiable {
    let venue: Venue
    let hours: HoursStatus
    let savedAt: Date
    var id: String { venue.id }
}

struct BeenEntry: Codable, Hashable, Identifiable {
    let venue: Venue
    let hours: HoursStatus
    let rating: Rating
    let ratedAt: Date
    var id: String { venue.id }
}

struct MyLists: Codable {
    var saved: [SavedEntry]
    var been: [BeenEntry]
}

struct CheckIn: Codable, Hashable, Identifiable {
    let venue: Venue
    /// When the plan ended: 5am after its night.
    let night: Date
    var id: String { venue.id }

    /// Which night: "last night", or "on Friday" for the one before (a
    /// check-in stays open 36 hours). Days run 5am to 5am, as nights do.
    var when: String {
        // New York's days, wherever the phone's clock is set: on Pacific
        // time a Friday plan read "last night" on Sunday (QA twelfth pass).
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let evening = calendar.startOfDay(for: night.addingTimeInterval(-6 * 3600))
        let today = calendar.startOfDay(for: Date().addingTimeInterval(-5 * 3600))
        let days = calendar.dateComponents([.day], from: evening, to: today).day ?? 1
        var weekday = Date.FormatStyle.dateTime.weekday(.wide)
        weekday.timeZone = calendar.timeZone
        return days <= 1 ? "last night" : "on \(evening.formatted(weekday))"
    }
}

struct CheckInsResponse: Codable { let checkIns: [CheckIn] }

// MARK: - Plans

struct Plan: Codable, Hashable, Identifiable {
    let id: String
    let owner: Person
    let isMine: Bool
    let venue: Venue
    let hours: HoursStatus
    let startsAt: Date
    let expiresAt: Date
    let note: String?
    let joined: [PersonRef]
    let otherJoinCount: Int
    var viewerJoined: Bool
}

struct PlansResponse: Codable { let plans: [Plan] }
struct PlanResponse: Codable { let plan: Plan }

// MARK: - Friends

struct FriendEntry: Codable, Hashable, Identifiable {
    let friendshipId: String
    let user: Person
    let mutualCount: Int
    let since: Date
    var id: String { friendshipId }
}

struct FriendsResponse: Codable {
    var friends: [FriendEntry]
    var incoming: [FriendEntry]
    var outgoing: [FriendEntry]
}

struct UserSearchResult: Codable, Hashable, Identifiable {
    let id: String
    let handle: String
    let firstName: String
    let lastName: String
    var relationship: Relationship
    var friendshipId: String?
    let mutualCount: Int

    var person: Person { Person(id: id, handle: handle, firstName: firstName, lastName: lastName) }
}

struct UserSearchResponse: Codable { let users: [UserSearchResult] }

struct UserActivity: Codable, Hashable {
    let loved: [Venue]
    let saved: [Venue]
}

struct UserProfile: Codable {
    let user: Person
    var relationship: Relationship
    var friendshipId: String?
    let mutualCount: Int
    let mutualFriends: [PersonRef]?
    let activity: UserActivity?
    let activityPrivate: Bool?
}

struct BlockedResponse: Codable { let users: [Person] }

/// The Friends tab: tonight's plans, open votes and the places friends love.
struct FriendsHome: Codable {
    let friendCount: Int
    let incomingRequestCount: Int
    var plans: [Plan]
    let picks: [GroupPick]
    var favorites: [Pick]
}

// MARK: - Group votes

struct GroupPick: Codable, Hashable, Identifiable {
    struct Creator: Codable, Hashable {
        let firstName: String
        let isMe: Bool
    }

    enum Status: String, Codable {
        case voting, locked, cancelled, expired
    }

    let id: String
    let token: String
    let title: String?
    let creator: Creator
    let anchorLabel: String?
    let status: Status
    let expiresAt: Date
    let lockedVenueId: String?
    let options: [GroupOption]
    let memberCount: Int
    let waitingOn: [String]
    /// Members still to vote whom this viewer can't see by name (D-027).
    let otherWaitingCount: Int?
    let myVoteOptionId: String?
    let myName: String?
    /// Once locked: the organizer's plan it became, while they're still going
    /// there, and whether you said you're in. Locking signs nobody up but the
    /// organizer. Nil if you can't join it (not the organizer's friend) or the
    /// organizer has changed plans.
    let plan: LockedPlan?
    /// The organizer made other plans or cancelled this one, so the result is
    /// off tonight. Optional: older servers don't send it.
    let planEnded: Bool?

    struct LockedPlan: Codable, Hashable {
        let id: String
        let viewerIn: Bool
    }

    /// Untitled votes are told apart by who started them.
    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return creator.isMe ? "Your group vote" : "\(creator.firstName)'s group vote"
    }
    var lockedOption: GroupOption? { options.first { $0.venue.id == lockedVenueId } }
    /// The options with the most votes: more than one when tied, none before any vote.
    var leaders: [GroupOption] {
        let top = options.map(\.voteCount).max() ?? 0
        return top > 0 ? options.filter { $0.voteCount == top } : []
    }
    /// The one option ahead, when there's no tie.
    var leadingOption: GroupOption? { leaders.count == 1 ? leaders[0] : nil }
    /// People who haven't voted, named or not.
    var waitingCount: Int { waitingOn.count + (otherWaitingCount ?? 0) }
    /// The leader can't be caught by the votes still to come.
    var isDecided: Bool {
        guard let leader = leadingOption else { return false }
        let runnerUp = options.filter { $0.id != leader.id }.map(\.voteCount).max() ?? 0
        return leader.voteCount > runnerUp + waitingCount
    }
    /// You're going to the locked place: the organizer, or you said you're in.
    var viewerGoing: Bool { status == .locked && plan?.viewerIn == true }
}

struct GroupOption: Codable, Hashable, Identifiable {
    let id: String
    let position: Int
    let venue: Venue
    let hours: HoursStatus
    let reasons: [Reason]
    let voteCount: Int
    /// Names this viewer may see; the rest of voteCount is otherVoterCount.
    let voters: [String]
    let otherVoterCount: Int?
}

struct GroupPickResponse: Codable { let pick: GroupPick }

// MARK: - Reference data

struct Option: Codable, Hashable, Identifiable {
    let key: String
    let label: String
    var id: String { key }
}

struct Area: Codable, Hashable, Identifiable {
    let slug: String
    let name: String
    /// The name New Yorkers use, where it's shorter ("Bed-Stuy"): for the
    /// map's area row when the whole name won't fit.
    let shortName: String?
    let borough: String
    let latitude: Double
    let longitude: Double
    let venueCount: Int
    var id: String { slug }
}

struct Meta: Codable {
    let vibes: [Option]
    let categories: [Option]
    let venueTags: [Option]
    let areas: [Area]

    func vibeLabel(_ key: String) -> String { vibes.first { $0.key == key }?.label ?? key }
    func area(_ slug: String) -> Area? { areas.first { $0.slug == slug } }
}

enum DismissReason: String, CaseIterable, Identifiable {
    case notMyVibe = "not_my_vibe", tooFar = "too_far", beenThere = "been_there", closed, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .notMyVibe: return "Not my vibe"
        case .tooFar: return "Too far"
        case .beenThere: return "Been there, not going back"
        case .closed: return "It's closed for good"
        case .other: return "Something else"
        }
    }
}

enum ReportKind: String, CaseIterable, Identifiable {
    case wrongHours = "wrong_hours", closed, wrongLocation = "wrong_location", notABar = "not_a_bar", other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wrongHours: return "The hours are wrong"
        case .closed: return "It's closed for good"
        case .wrongLocation: return "It's in the wrong place"
        case .notABar: return "It isn't a bar or club"
        case .other: return "Something else"
        }
    }
}

// MARK: - Formatting

enum Format {
    // Non-breaking spaces: at large text sizes "7 min walk" wraps as a whole,
    // never "7" on one line and "min walk" on the next.
    static func walk(_ minutes: Int?) -> String? {
        guard let minutes else { return nil }
        if minutes <= 1 { return "1\u{00A0}min\u{00A0}walk" }
        if minutes <= 40 { return "\(minutes)\u{00A0}min\u{00A0}walk" }
        return nil
    }

    static func distance(_ meters: Int?) -> String? {
        guard let meters else { return nil }
        let measurement = Measurement(value: Double(meters), unit: UnitLength.meters)
        return measurement.formatted(.measurement(width: .abbreviated, usage: .road)).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// "6 min walk", or the distance when it's too far to walk.
    static func howFar(walk: Int?, meters: Int?) -> String? {
        walk.flatMap { self.walk($0) } ?? distance(meters)
    }

    /// "Maya", "Maya and Sam", "Maya, Sam and 2 others"
    static func names(_ people: [String]) -> String {
        switch people.count {
        case 0: return ""
        case 1: return people[0]
        case 2: return "\(people[0]) and \(people[1])"
        case 3: return "\(people[0]), \(people[1]) and \(people[2])"
        default: return "\(people[0]), \(people[1]) and \(people.count - 2) others"
        }
    }

    /// Names plus people the viewer can't see by name: "Maya and 2 others",
    /// or "3 people" when there are no names.
    static func names(_ people: [String], others: Int) -> String {
        guard others > 0 else { return names(people) }
        switch people.count {
        case 0: return others == 1 ? "1 person" : "\(others) people"
        case 1: return "\(people[0]) and \(others) \(others == 1 ? "other" : "others")"
        default:
            let rest = people.count - 2 + others
            return "\(people[0]), \(people[1]) and \(rest) \(rest == 1 ? "other" : "others")"
        }
    }
}
