//
//  RecommendationView.swift
//  WhatsTheMove
//
//  "For You" tab. Renders the Phase 9 scoring engine output:
//    - MapKit map with tier-colored pins + friend-count badges
//    - Scrollable card list of every returned venue (default 10)
//    - Tap a card → zoom map + present BarDetailSheet (.medium detent)
//    - Degraded-state banners when prefs/location/presence are missing
//

import SwiftUI
import MapKit

struct RecommendationView: View {

    // MARK: - State

    @State private var venues: [RecommendedVenue] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var cameraPosition: MapCameraPosition = .automatic

    /// The venue the user last tapped — drives the map camera, the
    /// highlighted card, and the detail sheet.
    @State private var selectedVenue: RecommendedVenue?
    @State private var showingDetail = false

    /// Set when the user taps "Complete your profile" in the banner.
    @State private var showingProfileCompletion = false

    // MARK: - Dependencies

    @Environment(LocationManager.self) private var locationManager
    @Environment(AuthenticationManager.self) private var authManager

    // MARK: - Derived

    /// True when the result set has zero presence anywhere. In this state we
    /// drop social/crowd language in favor of a taste-only framing.
    private var noPresenceAnywhere: Bool {
        !venues.isEmpty && venues.allSatisfy { $0.totalPeopleHere == 0 }
    }

    private var locationUnavailable: Bool {
        locationManager.userLocation == nil
    }

    private var needsProfileCompletion: Bool {
        authManager.preferencesCompleted == false
    }

    private var listHeading: String {
        noPresenceAnywhere ? "Based on your taste" : "Tonight's Picks"
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                mapView
                    .frame(height: UIScreen.main.bounds.height * 0.42)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {

                        // Degraded-state banners stack at the top of the
                        // scroll area so they're visible above the fold but
                        // don't eat map real estate.
                        banners

                        Text(listHeading)
                            .font(.title2)
                            .fontWeight(.bold)
                            .padding(.horizontal)
                            .padding(.top, 8)

                        barListContent
                            .padding(.bottom, 20)
                    }
                }
                .background(Color.white)
                .refreshable {
                    selectedVenue = nil
                    // Run in an unstructured Task so the fetch isn't cancelled
                    // when SwiftUI rebuilds the ScrollView subtree mid-refresh.
                    await Task { await fetchRecommendations() }.value
                }
            }
            .navigationTitle("For You")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                locationManager.requestPermission()
                await fetchRecommendations()
            }
            .sheet(isPresented: $showingDetail) {
                if let venue = selectedVenue {
                    BarDetailSheet(venue: venue)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
            }
            .fullScreenCover(isPresented: $showingProfileCompletion) {
                ProfileCompletionView()
                    .environment(authManager)
            }
        }
    }

    // MARK: - Map

    private var mapView: some View {
        Map(position: $cameraPosition) {
            ForEach(venues) { venue in
                Annotation(
                    venue.name,
                    coordinate: CLLocationCoordinate2D(
                        latitude: venue.latitude,
                        longitude: venue.longitude
                    )
                ) {
                    BadgedPinView(
                        tier: venue.tier,
                        friendCount: venue.friendsHereCount,
                        isSelected: venue.id == selectedVenue?.id
                    )
                    .onTapGesture { handleTap(on: venue) }
                }
            }
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            MapCompass()
            MapUserLocationButton()
        }
    }

    // MARK: - Banners

    @ViewBuilder
    private var banners: some View {
        VStack(spacing: 8) {
            if needsProfileCompletion {
                Banner(
                    icon: "person.crop.circle.badge.exclamationmark",
                    tint: .tmOrange,
                    title: "Complete your profile",
                    subtitle: "Add your taste + favorites for better recommendations",
                    actionLabel: "Start"
                ) {
                    showingProfileCompletion = true
                }
            }
            if locationUnavailable {
                Banner(
                    icon: "location.slash",
                    tint: .gray,
                    title: "Location unavailable",
                    subtitle: "Enable location for distance-aware results",
                    actionLabel: nil,
                    action: nil
                )
            }
        }
        .padding(.horizontal)
        .padding(.top, 12)
    }

    // MARK: - List

    @ViewBuilder
    private var barListContent: some View {
        // Only show the full-screen loader on the first load (no data yet).
        // Pull-to-refresh keeps the existing list visible, preventing a
        // ScrollView subtree swap that would cancel the refresh task.
        if isLoading && venues.isEmpty && errorMessage == nil {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)

        } else if let error = errorMessage, venues.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40))
                    .foregroundColor(.orange)
                Text(error)
                    .font(.subheadline)
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                Button("Retry") {
                    Task { await fetchRecommendations() }
                }
                .foregroundColor(.tmOrange)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)

        } else if venues.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "mappin.slash")
                    .font(.system(size: 36))
                    .foregroundColor(.gray)
                Text("No venues nearby")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)

        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(venues.enumerated()), id: \.element.id) { index, venue in
                    BarCard(
                        venue: venue,
                        rank: index + 1,
                        isSelected: venue.id == selectedVenue?.id,
                        suppressSocialFraming: noPresenceAnywhere
                    )
                    .onTapGesture { handleTap(on: venue) }
                }
            }
            .padding(.horizontal)
        }
    }

    // MARK: - Selection

    private func handleTap(on venue: RecommendedVenue) {
        selectedVenue = venue
        let closeRegion = MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: venue.latitude,
                longitude: venue.longitude
            ),
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        )
        withAnimation(.easeInOut(duration: 0.4)) {
            cameraPosition = .region(closeRegion)
        }
        showingDetail = true
    }

    // MARK: - Data

    @MainActor
    private func fetchRecommendations() async {
        isLoading = true
        errorMessage = nil

        do {
            let coord = locationManager.userLocation
            let apiVenues = try await APIClient.shared.getRecommendations(
                latitude: coord?.latitude,
                longitude: coord?.longitude
            )
            venues = apiVenues.map { $0.toDomain() }
            withAnimation(.easeInOut(duration: 0.6)) {
                cameraPosition = .region(computeRegion(for: venues))
            }
        } catch is CancellationError {
            // Refresh gesture was cancelled — leave state alone.
        } catch let urlError as URLError where urlError.code == .cancelled {
            // URLSession task cancelled — same as above, don't surface.
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "Failed to load recommendations"
        }

        isLoading = false
    }

    // MARK: - Region fit

    private func computeRegion(for venues: [RecommendedVenue]) -> MKCoordinateRegion {
        guard !venues.isEmpty else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
                span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
            )
        }

        let lats = venues.map { $0.latitude }
        let lons = venues.map { $0.longitude }

        let center = CLLocationCoordinate2D(
            latitude: (lats.min()! + lats.max()!) / 2,
            longitude: (lons.min()! + lons.max()!) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((lats.max()! - lats.min()!) * 1.6, 0.01),
            longitudeDelta: max((lons.max()! - lons.min()!) * 1.6, 0.01)
        )
        return MKCoordinateRegion(center: center, span: span)
    }
}

// MARK: - BadgedPinView

/// Custom map pin. Tier drives the fill color; a small orange circle in
/// the top-right corner carries the friend-count badge when > 0. Scales up
/// slightly when selected so the chosen bar reads from across the map.
struct BadgedPinView: View {
    let tier: ScoreTier
    let friendCount: Int
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                Circle()
                    .fill(tier.pinColor)
                    .frame(width: isSelected ? 36 : 28, height: isSelected ? 36 : 28)
                    .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 1)
                Image(systemName: "wineglass.fill")
                    .font(.system(size: isSelected ? 16 : 13, weight: .bold))
                    .foregroundColor(.white)
            }
            .overlay(
                Circle().stroke(Color.white, lineWidth: 2)
            )

            if friendCount > 0 {
                Text("\(friendCount)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .frame(minWidth: 16, minHeight: 16)
                    .padding(.horizontal, 3)
                    .background(
                        Capsule().fill(Color.tmOrange)
                    )
                    .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
                    .offset(x: 6, y: -6)
            }
        }
        .scaleEffect(isSelected ? 1.08 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

// MARK: - BarCard

/// Redesigned row card. Shows rank, name, distance, matchReasons pills,
/// friend initial circles, and a 5-dot score indicator tinted by tier.
struct BarCard: View {
    let venue: RecommendedVenue
    let rank: Int
    let isSelected: Bool
    /// When true, the card hides social framing (friend pills, people-here
    /// count). Used when the whole result set has zero presence and we fall
    /// back to "Based on your taste" copy.
    let suppressSocialFraming: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Rank badge
            ZStack {
                Circle()
                    .fill(venue.tier.pinColor.opacity(0.15))
                    .frame(width: 30, height: 30)
                Text("\(rank)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(venue.tier.pinColor)
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                // Name + distance
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(venue.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let label = venue.distanceLabel {
                        Label(label, systemImage: "location.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.caption2)
                            .foregroundColor(.gray)
                    }
                }

                // Neighborhood / address fallback
                Text(venue.neighborhood ?? venue.address)
                    .font(.caption)
                    .foregroundColor(.gray)
                    .lineLimit(1)

                // Match reasons pills
                let reasons = displayReasons
                if !reasons.isEmpty {
                    FlowPills(items: reasons)
                        .padding(.top, 2)
                }

                // Friends-here avatar row
                if !suppressSocialFraming && !venue.friendsHere.isEmpty {
                    FriendsHereAvatars(
                        friends: venue.friendsHere,
                        totalCount: venue.friendsHereCount
                    )
                }
            }

            // Score indicator (5 dots)
            ScoreDots(score: venue.score, tier: venue.tier)
                .padding(.top, 2)
        }
        .padding(12)
        .background(isSelected ? Color.tmOrange.opacity(0.06) : Color.white)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isSelected ? Color.tmOrange.opacity(0.4) : Color.black.opacity(0.05),
                    lineWidth: isSelected ? 1.5 : 0.5
                )
        )
        .shadow(
            color: isSelected ? Color.tmOrange.opacity(0.15) : .black.opacity(0.04),
            radius: isSelected ? 8 : 3,
            x: 0, y: 2
        )
        .scaleEffect(isSelected ? 1.01 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }

    /// Filter reasons when social framing is suppressed so we don't show
    /// "N friends here" when nobody actually is anywhere.
    private var displayReasons: [String] {
        if suppressSocialFraming {
            return venue.matchReasons.filter { !$0.lowercased().contains("friend") }
        }
        return venue.matchReasons
    }
}

// MARK: - ScoreDots

/// Five-dot visual indicator. Dot count maps the score through absolute
/// thresholds — cold-start results (score ≈ 0.05) still show 1 dot so the
/// ordering is visible, while a packed-with-friends bar (score > 0.8) hits 5.
struct ScoreDots: View {
    let score: Double
    let tier: ScoreTier

    private var filledCount: Int {
        // Matches the tier thresholds in Models.swift, but subdivides them
        // so the card reads as "strength of the pick":
        //   score >= 0.60 → 5   (high tier cap)
        //   score >= 0.40 → 4   (high tier floor)
        //   score >= 0.20 → 3   (mid tier cap)
        //   score >= 0.10 → 2   (mid tier floor)
        //   score  > 0    → 1
        if score >= 0.60 { return 5 }
        if score >= 0.40 { return 4 }
        if score >= 0.20 { return 3 }
        if score >= 0.10 { return 2 }
        return 1
    }

    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                // Fill top-down so "5 dots" visually stacks.
                let isFilled = index >= (5 - filledCount)
                Circle()
                    .fill(isFilled ? tier.pinColor : Color.gray.opacity(0.2))
                    .frame(width: 6, height: 6)
            }
        }
    }
}

// MARK: - FlowPills

/// Wraps pill tags into multiple lines when the card is narrow. Colors the
/// first "friend" reason in tmOrange and the rest in a muted blue so the
/// social signal is visually dominant.
struct FlowPills: View {
    let items: [String]

    var body: some View {
        // SwiftUI doesn't have a native flow layout until iOS 16's Layout
        // API; the card is narrow enough that a single-line HStack with a
        // trailing "+N" overflow is the cleanest read for now.
        HStack(spacing: 6) {
            ForEach(items.prefix(2), id: \.self) { reason in
                Text(reason)
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(capsuleFill(for: reason))
                    .foregroundColor(capsuleText(for: reason))
                    .clipShape(Capsule())
                    .lineLimit(1)
            }
            if items.count > 2 {
                Text("+\(items.count - 2)")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.gray)
            }
        }
    }

    private func capsuleFill(for reason: String) -> Color {
        reason.lowercased().contains("friend")
            ? Color.tmOrange.opacity(0.15)
            : Color.blue.opacity(0.12)
    }

    private func capsuleText(for reason: String) -> Color {
        reason.lowercased().contains("friend") ? .tmOrange : .blue
    }
}

// MARK: - FriendsHereAvatars

struct FriendsHereAvatars: View {
    let friends: [FriendAtVenue]
    let totalCount: Int

    private let visible = 3

    var body: some View {
        HStack(spacing: -6) {
            ForEach(friends.prefix(visible)) { friend in
                Circle()
                    .fill(Color.tmOrange)
                    .frame(width: 22, height: 22)
                    .overlay(
                        Text(String(friend.firstName.prefix(1)))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            }
            if totalCount > visible {
                Circle()
                    .fill(Color.gray.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .overlay(
                        Text("+\(totalCount - visible)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            }
        }
    }
}

// MARK: - Banner

struct Banner: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    let actionLabel: String?
    let action: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.black)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            Spacer(minLength: 0)
            if let label = actionLabel, let action = action {
                Button(action: action) {
                    Text(label)
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(tint)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(12)
        .background(tint.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(tint.opacity(0.25), lineWidth: 1)
        )
        .cornerRadius(10)
    }
}

#Preview {
    RecommendationView()
        .environment(LocationManager.shared)
        .environment(AuthenticationManager.shared)
}
