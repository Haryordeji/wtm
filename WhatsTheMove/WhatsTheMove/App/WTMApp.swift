//
//  WTMApp.swift
//  WhatsTheMove
//
//  Entry point. App-wide state (Session, LocationService) is created here and
//  injected with .environment; screens keep their own state.
//

import SwiftUI
import UserNotifications

@main
struct WTMApp: App {
    @State private var session = Session()
    @State private var location = LocationService()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // UIKit-backed pieces (alerts, dialogs) take the brand tint too.
        UIView.appearance().tintColor = .wtmAccent
        // Set before launch finishes so a tap on a reminder isn't missed.
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(location)
                .tint(Color.wtmAccent)
                .task { await session.bootstrap() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                Task { await EventLogger.shared.flush() }
            }
        }
    }
}
