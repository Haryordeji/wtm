//
//  CloseFriendsView.swift
//  WhatsTheMove
//

import SwiftUI

struct CloseFriendsView: View {

    // MARK: - State

    @State private var closeFriends: [User] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Map placeholder (MapKit integration is a future milestone)
                mapPlaceholder

                // Close Friends list panel
                closeFriendsPanel
            }
            .navigationTitle("Close Friends")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await fetchCloseFriends()
            }
            .refreshable {
                await fetchCloseFriends()
            }
        }
    }

    // MARK: - Map Placeholder

    private var mapPlaceholder: some View {
        ZStack {
            Rectangle()
                .fill(Color.gray.opacity(0.15))

            VStack(spacing: 12) {
                Image(systemName: "map.fill")
                    .font(.system(size: 50))
                    .foregroundColor(.tmOrange.opacity(0.6))

                Text("Close Friends Map")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundColor(.gray)

                Text("Map coming soon")
                    .font(.subheadline)
                    .foregroundColor(.gray.opacity(0.7))

                // Avatar row — shows up to 3 close friends in the placeholder
                if !closeFriends.isEmpty {
                    HStack(spacing: 20) {
                        ForEach(closeFriends.prefix(3)) { friend in
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(Color.tmOrange)
                                    .frame(width: 40, height: 40)
                                    .overlay(
                                        Text(String(friend.displayName.prefix(1)))
                                            .font(.headline)
                                            .foregroundColor(.white)
                                    )

                                Text(friend.displayName.components(separatedBy: " ").first ?? "")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Close Friends Panel

    private var closeFriendsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Close Friends (\(closeFriends.count))")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 16)

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if let error = errorMessage {
                VStack(spacing: 8) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await fetchCloseFriends() }
                    }
                    .foregroundColor(.tmOrange)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else if closeFriends.isEmpty {
                VStack(spacing: 8) {
                    Text("No close friends yet")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    Text("Request close friends from your Profile tab")
                        .font(.caption)
                        .foregroundColor(.gray.opacity(0.8))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(closeFriends) { friend in
                            CloseFriendBubble(user: friend)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .frame(minHeight: 120, idealHeight: 140)
        .background(Color.white)
    }

    // MARK: - API

    @MainActor
    private func fetchCloseFriends() async {
        isLoading = true
        errorMessage = nil

        do {
            let response = try await APIClient.shared.getCloseFriends()
            closeFriends = response.closeFriends.map { $0.toUser() }
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "Failed to load close friends"
        }

        isLoading = false
    }
}

// MARK: - CloseFriendBubble

struct CloseFriendBubble: View {
    let user: User

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color.tmOrange.opacity(0.2))
                    .frame(width: 60, height: 60)

                Circle()
                    .stroke(Color.tmOrange, lineWidth: 2)
                    .frame(width: 60, height: 60)

                Image(systemName: "person.fill")
                    .font(.title2)
                    .foregroundColor(.tmOrange)
            }

            Text(user.displayName.components(separatedBy: " ").first ?? "")
                .font(.caption)
                .fontWeight(.medium)
                .lineLimit(1)
        }
        .frame(width: 70)
    }
}

#Preview {
    CloseFriendsView()
}
