//
//  BarDetailSheet.swift
//  WhatsTheMove
//
//  Half-sheet presented when the user taps a BarCard in RecommendationView.
//  Shows the full venue info, the three scoring components as mini bars,
//  the friends currently here (tappable into UserProfileCard), and a
//  "Favorite this bar" action that hooks into the FavoriteBar system.
//

import SwiftUI

struct BarDetailSheet: View {

    let venue: RecommendedVenue

    // MARK: - State

    @State private var existingFavorites: [APIFavoriteBar] = []
    @State private var favoritesLoaded = false
    @State private var favoriteActionInFlight = false
    @State private var favoriteActionError: String?

    /// Set when the user taps a friend in the friendsHere list. Loads the
    /// user's full profile via /users/:id and opens UserProfileCard when
    /// ready.
    @State private var pendingFriendUser: User?
    @State private var pendingFriendshipId: String?
    @State private var pendingCloseFriendshipId: String?
    @State private var friendLookupInFlight = false

    @Environment(\.dismiss) private var dismiss

    // MARK: - Derived

    private var isAlreadyFavorite: Bool {
        existingFavorites.contains { $0.venueId == venue.id }
    }

    private var favoritesFull: Bool {
        existingFavorites.count >= 5
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    header
                    metadataRow
                    scoreBreakdown

                    if venue.totalPeopleHere > 0 || !venue.friendsHere.isEmpty {
                        peopleHereSection
                    }

                    if let hours = venue.openingHours, !hours.isEmpty {
                        hoursSection(hours)
                    }

                    favoriteButton
                        .padding(.top, 4)
                }
                .padding(20)
            }
            .navigationTitle(venue.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.tmOrange)
                }
            }
            .task {
                await loadFavorites()
            }
            .sheet(item: $pendingFriendUser) { user in
                // Bind via a computed Binding because UserProfileCard takes
                // @Binding var user. We don't care about mutations here;
                // the sheet is one-shot.
                UserProfileCard(
                    user: Binding(get: { user }, set: { pendingFriendUser = $0 }),
                    friendshipId: pendingFriendshipId,
                    closeFriendshipId: pendingCloseFriendshipId,
                    onFriendshipChange: { pendingFriendUser = nil }
                )
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(venue.address)
                .font(.subheadline)
                .foregroundColor(.gray)

            HStack(spacing: 10) {
                if let rating = venue.rating {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                    if let total = venue.totalRatings {
                        Text("(\(total))")
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                }
                if let price = venue.priceLevel {
                    Text(String(repeating: "$", count: max(1, price)))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.gray)
                }
                if let miles = venue.distanceLabel {
                    Label(miles, systemImage: "location.fill")
                        .font(.caption)
                        .foregroundColor(.gray)
                }
            }

            if !venue.matchReasons.isEmpty {
                FlowPills(items: venue.matchReasons)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Metadata

    private var metadataRow: some View {
        HStack(spacing: 12) {
            if let neighborhood = venue.neighborhood {
                MetadataPill(icon: "mappin", text: neighborhood)
            }
            if let primaryType = venue.types.first(where: { $0 != "point_of_interest" && $0 != "establishment" && $0 != "food" }) {
                MetadataPill(icon: "tag", text: primaryType.replacingOccurrences(of: "_", with: " ").capitalized)
            }
        }
    }

    // MARK: - Score breakdown

    private var scoreBreakdown: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Why it's ranked here")
                .font(.subheadline)
                .fontWeight(.semibold)

            ScoreBar(label: "Social",  value: venue.socialScore,  tint: .tmOrange)
            ScoreBar(label: "Crowd",   value: venue.crowdScore,   tint: .blue)
            ScoreBar(label: "Bar fit", value: venue.barfitScore,  tint: .purple)
        }
        .padding(12)
        .background(Color.gray.opacity(0.06))
        .cornerRadius(10)
    }

    // MARK: - People here

    private var peopleHereSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("People here now")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Text("\(venue.totalPeopleHere)")
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundColor(.tmOrange)
            }

            if venue.friendsHere.isEmpty {
                Text("None of your friends are here yet")
                    .font(.caption)
                    .foregroundColor(.gray)
            } else {
                VStack(spacing: 8) {
                    ForEach(venue.friendsHere) { friend in
                        PresenceFriendRow(friend: friend) {
                            Task { await openFriendProfile(friend) }
                        }
                    }
                }
                if friendLookupInFlight {
                    ProgressView()
                        .padding(.top, 4)
                }
            }
        }
    }

    // MARK: - Hours

    private func hoursSection(_ hours: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Hours")
                .font(.subheadline)
                .fontWeight(.semibold)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(hours, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundColor(.gray)
                }
            }
        }
    }

    // MARK: - Favorite button

    private var favoriteButton: some View {
        VStack(spacing: 6) {
            Button {
                Task { await toggleFavorite() }
            } label: {
                HStack {
                    Image(systemName: isAlreadyFavorite ? "star.fill" : "star")
                    Text(favoriteButtonLabel)
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(favoriteButtonBackground)
                .foregroundColor(favoriteButtonForeground)
                .cornerRadius(10)
            }
            .disabled(!favoritesLoaded || favoriteActionInFlight || (favoritesFull && !isAlreadyFavorite))

            if let error = favoriteActionError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private var favoriteButtonLabel: String {
        if !favoritesLoaded { return "Loading favorites…" }
        if favoriteActionInFlight { return "Saving…" }
        if isAlreadyFavorite { return "Remove from favorites" }
        if favoritesFull { return "Favorites full (5 max)" }
        return "Favorite this bar"
    }

    private var favoriteButtonBackground: Color {
        if !favoritesLoaded || (favoritesFull && !isAlreadyFavorite) {
            return Color.gray.opacity(0.3)
        }
        return isAlreadyFavorite ? Color.red.opacity(0.12) : Color.tmOrange
    }

    private var favoriteButtonForeground: Color {
        if !favoritesLoaded || (favoritesFull && !isAlreadyFavorite) {
            return .gray
        }
        return isAlreadyFavorite ? .red : .white
    }

    // MARK: - Data

    @MainActor
    private func loadFavorites() async {
        do {
            existingFavorites = try await APIClient.shared.getFavoriteBars()
        } catch {
            print("BarDetailSheet: failed to load favorites — \(error)")
            existingFavorites = []
        }
        favoritesLoaded = true
    }

    @MainActor
    private func toggleFavorite() async {
        favoriteActionError = nil
        favoriteActionInFlight = true
        defer { favoriteActionInFlight = false }

        do {
            if isAlreadyFavorite {
                existingFavorites = try await removeAndReplace()
            } else {
                existingFavorites = try await appendAndReplace()
            }
        } catch let error as APIError {
            favoriteActionError = error.errorDescription
        } catch {
            favoriteActionError = "Couldn't update favorites"
        }
    }

    /// Append the current venue at the next available rank and replace-all
    /// via `PUT /api/favorite-bars`. Backend validates rank 1..5, uniqueness.
    private func appendAndReplace() async throws -> [APIFavoriteBar] {
        let nextRank = (existingFavorites.map { $0.rank }.max() ?? 0) + 1
        guard nextRank <= 5 else { return existingFavorites }
        let input = existingFavorites.map { FavoriteBarInput(venueId: $0.venueId, rank: $0.rank) }
            + [FavoriteBarInput(venueId: venue.id, rank: nextRank)]
        return try await APIClient.shared.updateFavoriteBars(input)
    }

    /// Remove this venue and shift higher ranks down so the set stays
    /// contiguous 1..N. Mirrors the backend's DELETE behavior.
    private func removeAndReplace() async throws -> [APIFavoriteBar] {
        let remaining = existingFavorites
            .filter { $0.venueId != venue.id }
            .sorted { $0.rank < $1.rank }
            .enumerated()
            .map { FavoriteBarInput(venueId: $0.element.venueId, rank: $0.offset + 1) }
        return try await APIClient.shared.updateFavoriteBars(remaining)
    }

    @MainActor
    private func openFriendProfile(_ friend: FriendAtVenue) async {
        friendLookupInFlight = true
        defer { friendLookupInFlight = false }
        do {
            let apiUser = try await APIClient.shared.getUserById(friend.userId)
            pendingFriendshipId = apiUser.friendshipId
            pendingCloseFriendshipId = apiUser.closeFriendshipId
            pendingFriendUser = apiUser.toUser()
        } catch {
            print("BarDetailSheet: failed to load friend \(friend.userId) — \(error)")
        }
    }
}

// MARK: - ScoreBar

/// Single component row: label, filled bar, trailing percentage.
struct ScoreBar: View {
    let label: String
    let value: Double      // [0, 1]
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(.gray)
                .frame(width: 55, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.gray.opacity(0.15))
                        .frame(height: 6)
                    Capsule()
                        .fill(tint)
                        .frame(
                            width: max(4, geo.size.width * CGFloat(max(0, min(1, value)))),
                            height: 6
                        )
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 10)

            Text("\(Int((value * 100).rounded()))%")
                .font(.caption)
                .monospacedDigit()
                .foregroundColor(.gray)
                .frame(width: 34, alignment: .trailing)
        }
    }
}

// MARK: - MetadataPill

struct MetadataPill: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
            Text(text)
                .font(.caption2)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.gray.opacity(0.1))
        .foregroundColor(.gray)
        .clipShape(Capsule())
    }
}

// MARK: - PresenceFriendRow

struct PresenceFriendRow: View {
    let friend: FriendAtVenue
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.tmOrange)
                    .frame(width: 32, height: 32)
                    .overlay(
                        Text(String(friend.firstName.prefix(1)))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(friend.firstName)
                        .font(.subheadline)
                        .foregroundColor(.black)
                    Text("@\(friend.handle)")
                        .font(.caption)
                        .foregroundColor(.gray)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
