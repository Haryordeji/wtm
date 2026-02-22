//
//  MainTabView.swift
//  WhatsTheMove
//

import SwiftUI

struct MainTabView: View {
    @State private var selectedTab = 0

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
    }
}

#Preview {
    MainTabView()
        .environment(AuthenticationManager.shared)
}
