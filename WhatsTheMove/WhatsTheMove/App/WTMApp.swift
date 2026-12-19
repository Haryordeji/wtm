//
//  WTMApp.swift
//  WhatsTheMove
//
//  Entry point. App-wide state (Session, LocationService) is created here and
//  injected with .environment; screens keep their own state.
//

import SwiftUI
import MapKit
import UserNotifications

@main
struct WTMApp: App {
    @State private var session = Session()
    @State private var location = LocationService()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        AccessibilityDump.startIfRequested()
        #endif
        // UIKit-backed pieces (alerts, dialogs) take the brand tint too.
        UIView.appearance().tintColor = .wtmAccent
        // Except inside maps: your location and the button that finds you
        // keep the system blue, as in Maps, so you don't read as one more
        // orange pin. Pins set their own color.
        UIView.appearance(whenContainedInInstancesOf: [MKMapView.self]).tintColor = .systemBlue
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
