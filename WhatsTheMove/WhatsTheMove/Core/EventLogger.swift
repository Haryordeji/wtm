//
//  EventLogger.swift
//  WhatsTheMove
//
//  Logs that picks were seen, shared and headed to, by rank and surface, so
//  recommendation quality can be measured by what people do next (DECISIONS
//  D-016). Saves, ratings, plans and opens are logged by the server itself.
//  No coordinates and no places: which places someone was shown says where
//  they were (D-035). Tonight's impressions also feed SeenPicks, on the phone.
//

import Foundation

@MainActor
final class EventLogger {
    static let shared = EventLogger()

    enum Surface: String {
        case tonight, map, explore, friends, venue, search, profile, onboarding, lists, group
    }

    private var queue: [[String: Any]] = []
    private var seenImpressions = Set<String>()
    private var flushTask: Task<Void, Never>?

    private init() {}

    func impression(venueId: String, surface: Surface, requestId: String?, position: Int) {
        // Once per list load is enough.
        guard seenImpressions.insert("\(requestId ?? "-"):\(venueId)").inserted else { return }
        if surface == .tonight || surface == .map { SeenPicks.record(venueId) }
        var event: [String: Any] = ["type": "impression", "surface": surface.rawValue, "position": position]
        if let requestId { event["requestId"] = requestId }
        enqueue(event)
    }

    func share(venueId: String, surface: Surface) {
        SeenPicks.acted(on: venueId)
        enqueue(["type": "share", "surface": surface.rawValue])
    }

    func directions(venueId: String, surface: Surface) {
        SeenPicks.acted(on: venueId)
        enqueue(["type": "directions", "surface": surface.rawValue])
    }

    /// Signing out: nothing queued goes out later under the next account.
    func clear() {
        flushTask?.cancel()
        flushTask = nil
        queue.removeAll()
        seenImpressions.removeAll()
    }

    /// Sends what's queued now (going to the background, or a full queue).
    func flush() async {
        flushTask?.cancel()
        flushTask = nil
        await send()
    }

    private func send() async {
        guard !queue.isEmpty, APIClient.shared.token != nil else { return }
        let batch = Array(queue.prefix(100))
        queue.removeFirst(batch.count)
        // Best effort: measurement must never get in the way of the app.
        try? await APIClient.shared.send("POST", "events", body: ["events": batch])
    }

    private func enqueue(_ event: [String: Any]) {
        queue.append(event)
        if queue.count >= 30 {
            Task { await flush() }
        } else if flushTask == nil {
            flushTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                // Not flush(): it cancels the timer, which is this task, and a
                // cancelled task's request fails before it's sent.
                self.flushTask = nil
                await self.send()
            }
        }
    }
}
