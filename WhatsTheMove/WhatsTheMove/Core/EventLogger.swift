//
//  EventLogger.swift
//  WhatsTheMove
//
//  Logs which picks people saw, shared and got directions to, so recommendation
//  quality can be measured by what people do next (DECISIONS D-016). Saves,
//  ratings, plans and opens are logged by the server itself. No coordinates.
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
        var event: [String: Any] = ["type": "impression", "venueId": venueId, "surface": surface.rawValue, "position": position]
        if let requestId { event["requestId"] = requestId }
        enqueue(event)
    }

    func share(venueId: String, surface: Surface) {
        enqueue(["type": "share", "venueId": venueId, "surface": surface.rawValue])
    }

    func directions(venueId: String, surface: Surface) {
        enqueue(["type": "directions", "venueId": venueId, "surface": surface.rawValue])
    }

    func flush() async {
        flushTask?.cancel()
        flushTask = nil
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
                guard !Task.isCancelled else { return }
                await self?.flush()
            }
        }
    }
}
