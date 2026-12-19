//
//  MainTabView.swift
//  WhatsTheMove
//
//  Three tabs (DECISIONS D-010): Tonight answers "where should I go?",
//  Friends answers "what's happening in my circle?", You holds your lists,
//  taste and privacy.
//

import SwiftUI

enum AppTab: Hashable {
    case tonight, friends, you
}

struct MainTabView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = .tonight
    @State private var requestCount = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab("Tonight", systemImage: "moon.stars", value: AppTab.tonight) {
                TonightView()
            }
            Tab("Friends", systemImage: "person.2", value: AppTab.friends) {
                FriendsView()
            }
            .badge(requestCount)
            Tab("You", systemImage: "person.crop.circle", value: AppTab.you) {
                YouView()
            }
        }
        .task(id: session.changeCounter) { await refreshBadge() }
        // A tap on "How was it?" lands on Tonight, where the check-in card is.
        .onChange(of: CheckInRequests.shared.count, initial: true) { _, count in
            if count > 0 { selection = .tonight }
        }
        #if DEBUG
        .onAppear { if let tab = DebugLaunch.tab { selection = tab } }
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshBadge() } }
        }
    }

    private func refreshBadge() async {
        if let friends: FriendsResponse = try? await APIClient.shared.get("friends") {
            requestCount = friends.incoming.count
        }
    }
}

#Preview {
    MainTabView()
        .environment(Session())
        .environment(LocationService())
}
