//
//  SeenPicks.swift
//  WhatsTheMove
//
//  Which Tonight picks this phone showed in the last week with nothing done
//  about them, counted once a night, sent with each Tonight request so they
//  rotate out gently over the week, not within an evening of reloads. The
//  memory stays on the phone: places shown near someone say where they were,
//  so the server uses it for that one list and keeps nothing (DECISIONS D-035).
//

import Foundation

@MainActor
enum SeenPicks {
    private static let key = "wtmSeenPicks"
    private static let window: TimeInterval = 7 * 24 * 3600
    /// The server reads at most this many places (SEEN.MAX_PLACES).
    private static let maxPlaces = 100
    /// A week of nights, and one to spare.
    private static let maxNights = 8
    private static let newYork: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }()

    /// venueId -> when a list showed it (seconds since 1970), within the window.
    private static var shown: [String: [TimeInterval]] =
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [TimeInterval]]) ?? [:]

    // MARK: - Recording

    /// A list showed this pick. Once a night: reloads, a vibe or an area
    /// change, Undo and relaunching all show the same evening's picks again.
    static func record(_ venueId: String) {
        let now = Date()
        if let last = shown[venueId]?.last, night(of: Date(timeIntervalSince1970: last)) == night(of: now) { return }
        shown[venueId] = Array((shown[venueId, default: []] + [now.timeIntervalSince1970]).suffix(maxNights))
        save()
    }

    /// The night a moment belongs to: New York, 5am to 5am, as the server
    /// counts nights for plans and votes.
    private static func night(of date: Date) -> DateComponents {
        newYork.dateComponents([.year, .month, .day], from: date.addingTimeInterval(-5 * 3600))
    }

    /// Opened, saved, shared or headed to: no longer a skipped pick.
    static func acted(on venueId: String) {
        guard shown.removeValue(forKey: venueId) != nil else { return }
        save()
    }

    /// Signing out forgets it, so the next person on this phone starts fresh.
    static func clear() {
        shown = [:]
        UserDefaults.standard.removeObject(forKey: key)
    }

    // MARK: - Sending

    /// The X-WTM-Seen header: "venueId:nights,...", most recently shown first.
    /// Tonight's sightings count from tomorrow, so the list holds still while
    /// someone is deciding.
    static func header() -> [String: String] {
        prune()
        let tonight = night(of: Date())
        let pairs = newestFirst().compactMap { venueId, times -> String? in
            let nights = times.filter { night(of: Date(timeIntervalSince1970: $0)) != tonight }.count
            return nights > 0 ? "\(venueId):\(nights)" : nil
        }
        let sent = pairs.prefix(maxPlaces)
        return sent.isEmpty ? [:] : ["X-WTM-Seen": sent.joined(separator: ",")]
    }

    // MARK: - Storage

    private static func newestFirst() -> [(key: String, value: [TimeInterval])] {
        shown.sorted { ($0.value.last ?? 0) > ($1.value.last ?? 0) }
    }

    private static func prune() {
        let cutoff = Date().timeIntervalSince1970 - window
        shown = shown.compactMapValues { times in
            let kept = times.filter { $0 > cutoff }
            return kept.isEmpty ? nil : kept
        }
    }

    private static func save() {
        prune()
        // Only what the server can use, plus room for picks that come back.
        if shown.count > maxPlaces * 2 {
            shown = Dictionary(uniqueKeysWithValues: newestFirst().prefix(maxPlaces * 2).map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(shown, forKey: key)
    }
}
