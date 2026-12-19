//
//  WelcomeView.swift
//  WhatsTheMove
//
//  First screen for someone signed out. Shows what a pick looks like (a place
//  and the reasons it fits) before asking for anything.
//

import SwiftUI

struct WelcomeView: View {
    #if DEBUG
    @State private var debugSignUp = DebugLaunch.welcomeRoute == "signUp"
    @State private var debugSignIn = DebugLaunch.welcomeRoute == "signIn"
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xxl) {
                    Text("WTM")
                        .font(.system(.headline, design: .serif).weight(.bold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: Space.m) {
                        Text("Where should we go tonight?")
                            .font(.system(.largeTitle, design: .serif).weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Picks that fit you and your friends, with the reason each one fits. Decide together with one link.")
                            .font(.title3)
                            .foregroundStyle(Color.wtmSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    SamplePick()
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.xxl)
                .padding(.bottom, Space.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Space.s) {
                    NavigationLink("Get started") { SignUpView() }
                        .buttonStyle(.primary)
                    NavigationLink("I have an account") { SignInView() }
                        .font(.headline)
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.s)
                .background(Color(.systemBackground))
            }
            .background(Color(.systemBackground))
            #if DEBUG
            .navigationDestination(isPresented: $debugSignUp) { SignUpView() }
            .navigationDestination(isPresented: $debugSignIn) { SignInView() }
            #endif
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

/// An illustration of a pick, so the value is clear before signing up.
private struct SamplePick: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("The Corner Bar")
                    .font(.venueName(.title3))
                Text("Cocktail bar · East Village · 6 min walk")
                    .font(.subheadline)
                    .foregroundStyle(Color.wtmSecondary)
            }
            VStack(alignment: .leading, spacing: Space.s) {
                ReasonRow(reason: Reason(kind: "friends_going", text: "Maya is going tonight"))
                ReasonRow(reason: Reason(kind: "friends_loved", text: "Sam and Jordan loved it"))
                ReasonRow(reason: Reason(kind: "taste", text: "Matches your taste for cocktails"))
            }
        }
        .cardBackground(Color(.secondarySystemBackground))
        .overlay(alignment: .topTrailing) {
            Text("Example")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.wtmSecondary)
                .padding(Space.m)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Example pick: The Corner Bar, East Village. Maya is going tonight. Sam and Jordan loved it. Matches your taste for cocktails.")
    }
}

#Preview {
    WelcomeView()
        .environment(Session())
}
