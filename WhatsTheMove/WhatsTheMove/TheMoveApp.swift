//
//  TheMoveApp.swift
//  TheMove
//
//  Created for demo - Week 1
//

import SwiftUI

@main
struct TheMoveApp: App {
    var body: some Scene {
        WindowGroup {
            MainTabView()
        }
    }
}

// MARK: - Brand Colors
extension Color {
    static let tmOrange = Color(red: 0.95, green: 0.6, blue: 0.25)
    static let tmBackground = Color(red: 0.98, green: 0.97, blue: 0.95)
}
