//
//  CheckInReminder.swift
//  WhatsTheMove
//
//  After you commit to a place for tonight, a local notification the next
//  afternoon asks how it was. One tap there is what teaches WTM your taste
//  (DECISIONS D-010). Nothing leaves the phone: local notifications only.
//
//  Permission is asked in context and explained first: the app offers the
//  reminder (ReminderOffer) and only a "Remind me" shows the system prompt.
//

import SwiftUI
import UserNotifications

enum CheckInReminder {
    /// Schedules when already allowed. Returns an offer to show when we
    /// haven't asked yet, and nil when allowed or declined.
    static func scheduleOrOffer(venueId: String, venueName: String) async -> ReminderOffer? {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            await add(venueId: venueId, venueName: venueName)
            return nil
        case .notDetermined:
            // "Not now" holds for two weeks, so the offer doesn't follow every plan.
            if let declined = UserDefaults.standard.object(forKey: declinedKey) as? Date,
               Date().timeIntervalSince(declined) < 14 * 24 * 3600 { return nil }
            return ReminderOffer(venueId: venueId, venueName: venueName)
        default:
            return nil
        }
    }

    private static let declinedKey = "checkInReminder.declinedAt"

    /// After "Not now".
    static func declined() {
        UserDefaults.standard.set(Date(), forKey: declinedKey)
    }

    /// After the person said yes to the offer.
    static func requestAndSchedule(_ offer: ReminderOffer) async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if granted { await add(venueId: offer.venueId, venueName: offer.venueName) }
    }

    static func cancel(venueId: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["checkin-\(venueId)"])
    }

    private static func add(venueId: String, venueName: String) async {
        let content = UNMutableNotificationContent()
        content.title = "How was \(venueName)?"
        content.body = "One tap, and your picks get better."
        content.userInfo = ["venueId": venueId]

        // Tomorrow at 1pm local time (today, if it's already past midnight).
        let calendar = Calendar.current
        let now = Date()
        let base = calendar.component(.hour, from: now) < 6 ? now : calendar.date(byAdding: .day, value: 1, to: now)!
        var when = calendar.dateComponents([.year, .month, .day], from: base)
        when.hour = 13

        let request = UNNotificationRequest(
            identifier: "checkin-\(venueId)",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}

struct ReminderOffer: Identifiable, Hashable {
    let venueId: String
    let venueName: String
    var id: String { venueId }
}

extension View {
    /// Explains the reminder before the system permission prompt.
    func reminderOffer(_ offer: Binding<ReminderOffer?>) -> some View {
        alert(
            "Remind you tomorrow?",
            isPresented: Binding(get: { offer.wrappedValue != nil }, set: { if !$0 { offer.wrappedValue = nil } }),
            presenting: offer.wrappedValue
        ) { current in
            Button("Remind me") { Task { await CheckInReminder.requestAndSchedule(current) } }
            Button("Not now", role: .cancel) { CheckInReminder.declined() }
        } message: { current in
            Text("Tomorrow afternoon we'll ask how \(current.venueName) was. One tap, and your picks get better.")
        }
    }
}

// MARK: - Opening the app from a reminder

/// Counts taps on check-in reminders, so the tab bar can switch to Tonight and
/// Tonight can load the check-in card, even when the app was only suspended,
/// and keeps which place the last one was about.
@MainActor @Observable
final class CheckInRequests {
    static let shared = CheckInRequests()
    private(set) var count = 0
    private(set) var venueId: String?
    /// Taps Tonight has opened. A tap that launched the app comes before
    /// Tonight is on screen, so it waits here (QA eleventh pass).
    @ObservationIgnored private var opened = 0
    func bump(venueId: String?) {
        self.venueId = venueId
        count += 1
    }
    /// Whether a tap is waiting to be opened; it counts as opened now.
    func take() -> Bool {
        defer { opened = count }
        return count > opened
    }
}

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let venueId = response.notification.request.content.userInfo["venueId"] as? String
        await MainActor.run { CheckInRequests.shared.bump(venueId: venueId) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
