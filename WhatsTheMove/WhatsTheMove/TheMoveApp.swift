//
//  TheMoveApp.swift
//  TheMove
//
//  Updated with authentication flow
//

import SwiftUI

@main
struct TheMoveApp: App {
    @State private var authManager = AuthenticationManager.shared
    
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
        }
    }
}

// MARK: - Brand Colors
extension Color {
    static let tmOrange = Color(red: 0.95, green: 0.6, blue: 0.25)
    static let tmBackground = Color(red: 0.98, green: 0.97, blue: 0.95)
}
