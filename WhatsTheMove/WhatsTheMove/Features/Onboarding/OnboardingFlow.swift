//
//  OnboardingFlow.swift
//  WhatsTheMove
//
//  After sign-up: vibes, then location (When In Use, explained first), then a
//  few places you love. Under a minute, and enough for good first picks with no
//  friends on WTM yet (DECISIONS D-014).
//

import SwiftUI
import CoreLocation

struct OnboardingFlow: View {
    enum Step: Hashable { case location, favorites }

    @State private var path: [Step] = Self.initialPath

    private static var initialPath: [Step] {
        #if DEBUG
        switch DebugLaunch.onboardingStep {
        case "location": return [.location]
        case "favorites": return [.location, .favorites]
        default: return []
        }
        #else
        return []
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            VibesStep { path.append(.location) }
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .location: LocationStep { path.append(.favorites) }
                    case .favorites: FavoritesPicker(purpose: .onboarding)
                    }
                }
        }
    }
}

// MARK: - Shared layout

/// Title, explanation, content, and one button pinned to the bottom.
private struct StepScaffold<Content: View>: View {
    let title: String
    let message: String
    let buttonTitle: String
    var buttonEnabled = true
    var isWorking = false
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(title)
                        .font(.system(.largeTitle, design: .serif).weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message)
                        .font(.body)
                        .foregroundStyle(Color.wtmSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Space.s) {
                ProgressButton(title: buttonTitle, isWorking: isWorking, action: action)
                    .disabled(!buttonEnabled)
                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.headline)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.s)
            .background(Color(.systemBackground))
        }
        .background(Color(.systemBackground))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 1. Vibes

private struct VibesStep: View {
    @Environment(Session.self) private var session
    let next: () -> Void

    @State private var selected: Set<String> = []
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        StepScaffold(
            title: "What's your kind of night?",
            message: "Pick a few. Your first picks start here, and they get sharper every time you go out.",
            buttonTitle: selected.count < 2 ? "Pick at least 2" : "Continue",
            buttonEnabled: selected.count >= 2,
            isWorking: isWorking,
            action: save
        ) {
            if let vibes = session.meta?.vibes {
                FlowLayout {
                    ForEach(vibes) { vibe in
                        Chip(title: vibe.label, isSelected: selected.contains(vibe.key)) {
                            if selected.contains(vibe.key) { selected.remove(vibe.key) } else { selected.insert(vibe.key) }
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: selected)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await session.loadMeta() }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(Color.wtmError)
            }
        }
        .onAppear { selected = Set(session.me?.vibes ?? []) }
    }

    private func save() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await session.update(["vibes": Array(selected)])
                next()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}

// MARK: - 2. Location

private struct LocationStep: View {
    @Environment(LocationService.self) private var location
    let next: () -> Void
    @State private var isWorking = false

    var body: some View {
        StepScaffold(
            title: "Find good spots near you",
            message: "WTM uses your location only while the app is open, to rank places near you. It's never stored, and friends never see it.",
            buttonTitle: location.access == .notDetermined ? "Allow location" : "Continue",
            isWorking: isWorking,
            secondaryTitle: location.access == .notDetermined ? "Not now, I'll pick a neighborhood" : nil,
            secondaryAction: next,
            action: allow
        ) {
            VStack(alignment: .leading, spacing: Space.l) {
                PrivacyPoint(symbol: "location", text: "Only while you're using WTM. No background tracking.")
                PrivacyPoint(symbol: "eye.slash", text: "Friends see where you plan to go, never where you are.")
                PrivacyPoint(symbol: "map", text: "No location? Browse any neighborhood instead.")
            }
        }
    }

    private func allow() {
        guard location.access == .notDetermined else { return next() }
        isWorking = true
        Task {
            await location.requestAccess()
            isWorking = false
            next()
        }
    }
}

private struct PrivacyPoint: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 3. Favorites

#Preview {
    OnboardingFlow()
        .environment(Session())
        .environment(LocationService())
}
