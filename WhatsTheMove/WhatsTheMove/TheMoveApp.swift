//
//  TheMoveApp.swift
//  TheMove
//
//  App entry point.  Both AuthenticationManager and LocationManager are
//  injected into the environment here so any child view can access them.
//

import SwiftUI

@main
struct TheMoveApp: App {
    @State private var authManager = AuthenticationManager.shared
    @State private var locationManager = LocationManager.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if authManager.isAuthenticated {
                    MainTabView()
                } else {
                    LoginView()
                }
            }
            .environment(authManager)
            .environment(locationManager)
        }
    }
}

// MARK: - Brand Colors

extension Color {
    static let tmOrange = Color(red: 0.95, green: 0.6, blue: 0.25)
    static let tmBackground = Color(red: 0.98, green: 0.97, blue: 0.95)
}
