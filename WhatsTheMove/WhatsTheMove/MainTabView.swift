//
//  MainTabView.swift
//  WhatsTheMove
//

import SwiftUI

struct MainTabView: View {
    @State private var selectedTab = 0
    @State private var showingCompletion = false
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(LocationManager.self) private var locationManager

    var body: some View {
        TabView(selection: $selectedTab) {
            RecommendationView()
                .tabItem {
                    Image(systemName: "mappin.and.ellipse")
                    Text("For You")
                }
                .tag(0)

            CloseFriendsView()
                .tabItem {
                    Image(systemName: "heart.circle.fill")
                    Text("Close Friends")
                }
                .tag(1)

            ProfileView()
                .tabItem {
                    Image(systemName: "person.circle")
                    Text("Profile")
                }
                .tag(2)
        }
        .tint(Color.tmOrange)
        .task {
            await authManager.checkPreferencesStatus()
            if authManager.preferencesCompleted == false {
                showingCompletion = true
            }
            locationManager.requestPermission()
            locationManager.startPresenceMonitoring()
        }
        .onChange(of: authManager.preferencesCompleted) { _, newValue in
            if newValue == false { showingCompletion = true }
            if newValue == true  { showingCompletion = false }
        }
        .fullScreenCover(isPresented: $showingCompletion) {
            ProfileCompletionView()
                .environment(authManager)
        }
    }
}

#Preview {
    MainTabView()
        .environment(AuthenticationManager.shared)
}
