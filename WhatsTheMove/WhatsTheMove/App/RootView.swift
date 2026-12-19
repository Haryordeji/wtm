//
//  RootView.swift
//  WhatsTheMove
//
//  Signed out -> welcome; signed up but not set up -> onboarding; else the tabs.
//  Also blocks the app when the server says this version is too old.
//

import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session
    @State private var needsUpdate = false

    var body: some View {
        ZStack {
            switch session.phase {
            case .launching:
                LaunchView()
            case .signedOut:
                WelcomeView()
            case .onboarding:
                OnboardingFlow()
            case .ready:
                MainTabView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        .task { await checkVersion() }
        .fullScreenCover(isPresented: $needsUpdate) { UpdateRequiredView() }
    }

    private func checkVersion() async {
        guard let minimum = await APIClient.shared.minimumAppVersion() else { return }
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        needsUpdate = current.compare(minimum, options: .numeric) == .orderedAscending
    }
}

/// Shown for the moment it takes to read the saved session.
struct LaunchView: View {
    var body: some View {
        Text("WTM")
            .font(.system(.largeTitle, design: .serif).weight(.bold))
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .accessibilityLabel("WTM is loading")
    }
}

struct UpdateRequiredView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Update WTM", systemImage: "arrow.down.app")
        } description: {
            Text("This version is too old to keep working. Update from the App Store to carry on.")
        }
        .interactiveDismissDisabled()
    }
}

#Preview {
    RootView()
        .environment(Session())
        .environment(LocationService())
}
