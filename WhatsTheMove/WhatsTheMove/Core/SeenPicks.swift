//
//  SeenPicks.swift
//  WhatsTheMove
//
//  Which Tonight picks this phone showed in the last week with nothing done
//  about them, sent with each Tonight request so they rotate out gently. The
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

    /// venueId -> when a list showed it (seconds since 1970), within the window.
    private static var shown: [String: [TimeInterval]] =
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [TimeInterval]]) ?? [:]

    // MARK: - Recording

    /// A list showed this pick. The caller counts each list load once.
    static func record(_ venueId: String) {
        shown[venueId, default: []].append(Date().timeIntervalSince1970)
        save()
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

    /// The X-WTM-Seen header: "venueId:count,...", most recently shown first.
    static func header() -> [String: String] {
        prune()
        let pairs = newestFirst().prefix(maxPlaces).map { "\($0.key):\($0.value.count)" }
        return pairs.isEmpty ? [:] : ["X-WTM-Seen": pairs.joined(separator: ",")]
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
