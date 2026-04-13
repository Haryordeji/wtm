//
//  CloseFriendsView.swift
//  WhatsTheMove
//

import SwiftUI
import MapKit

struct CloseFriendsView: View {

    // MARK: - State

    @State private var closeFriends: [User] = []
    @State private var closeFriendPresences: [FriendPresence] = []
    @State private var closeFriendLocations: [CloseFriendLocation] = []
    @State private var selectedFriendId: String?
    @State private var isLoadingPanel = false
    @State private var isEnablingSharing = false
    @State private var panelError: String?
    @State private var enableError: String?
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
            span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        )
    )

    @Environment(LocationManager.self) private var locationManager
    @Environment(AuthenticationManager.self) private var authManager

    // Sharing is all-or-nothing: if the user opts out, they can't see anyone
    // else either. Drives the top-half branching between opt-in card and map.
    private var sharingEnabled: Bool {
        authManager.currentUser?.locationSharingEnabled ?? false
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if sharingEnabled {
                    mapView
                        .frame(maxHeight: .infinity)
                } else {
                    optInCard
                        .frame(maxHeight: .infinity)
                }

                closeFriendsPanel
            }
            .navigationTitle("Close Friends")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await loadPanel()
                if sharingEnabled {
                    await loadLocations()
                }
                // 30s poll loop — auto-cancelled when the view disappears
                // because .task tears down its Task on view removal.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    if Task.isCancelled { break }
                    if sharingEnabled {
                        await loadLocations()
                    }
                }
            }
            .refreshable {
                await loadPanel()
                if sharingEnabled {
                    await loadLocations()
                }
            }
        }
    }

    // MARK: - Map

    private var mapView: some View {
        ZStack(alignment: .top) {
            Map(position: $cameraPosition, selection: $selectedFriendId) {
                ForEach(closeFriendLocations) { friend in
                    Annotation(
                        friend.firstName,
                        coordinate: CLLocationCoordinate2D(
                            latitude: friend.latitude,
                            longitude: friend.longitude
                        )
                    ) {
                        LocationPinView(
                            friend: friend,
                            isSelected: selectedFriendId == friend.userId
                        )
                    }
                    .tag(friend.userId)
                }
                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapUserLocationButton()
            }

            if closeFriendLocations.isEmpty {
                emptyMapBanner
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
            }
        }
    }

    private var emptyMapBanner: some View {
        Text("None of your close friends are sharing right now")
            .font(.footnote)
            .foregroundColor(.primary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
            )
    }

    // MARK: - Opt-In Card

    private var optInCard: some View {
        VStack(spacing: 20) {
            Spacer()

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Color.tmOrange.opacity(0.15))
                        .frame(width: 88, height: 88)
                    Image(systemName: "location.circle.fill")
                        .font(.system(size: 56))
                        .foregroundColor(.tmOrange)
                }

                Text("See where your close friends are")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.center)

                Text("Location sharing is mutual — you share to see, and you can stop anytime.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                if let enableError {
                    Text(enableError)
                        .font(.caption)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                }

                Button(action: { Task { await enableSharing() } }) {
                    HStack {
                        if isEnablingSharing {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text("Enable Location Sharing")
                                .font(.headline)
                                .foregroundColor(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.tmOrange)
                    .cornerRadius(12)
                }
                .disabled(isEnablingSharing)
                .padding(.top, 4)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.gray.opacity(0.08))
            )
            .padding(.horizontal, 24)

            Spacer()
        }
    }

    // MARK: - Close Friends Panel

    private var closeFriendsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Close Friends (\(closeFriends.count))")
                .font(.headline)
                .padding(.horizontal)
                .padding(.top, 16)

            if isLoadingPanel {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if let error = panelError {
                VStack(spacing: 8) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await loadPanel() }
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
                            CloseFriendBubble(
                                user: friend,
                                isOut: isOut(friend: friend)
                            )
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
    private func loadPanel() async {
        isLoadingPanel = true
        panelError = nil

        async let closeFriendsCall = APIClient.shared.getCloseFriends()
        async let friendsPresenceCall = APIClient.shared.getFriendsPresence()

        do {
            let cfResponse = try await closeFriendsCall
            closeFriends = cfResponse.closeFriends.map { $0.toUser() }

            let presenceResponse = try? await friendsPresenceCall
            let closeFriendIds = Set(closeFriends.map { $0.backendId })
            closeFriendPresences = (presenceResponse?.friends ?? [])
                .filter { closeFriendIds.contains($0.userId) }
        } catch let error as APIError {
            panelError = error.errorDescription
        } catch {
            panelError = "Failed to load close friends"
        }

        isLoadingPanel = false
    }

    /// Fetch close friend map locations. On network failure we intentionally
    /// keep the previous snapshot so pins don't blink off — stale data is
    /// better than a blank map for a 30s poll. The `SHARING_DISABLED` case is
    /// already swallowed inside APIClient, so here we treat `sharingEnabled`
    /// in the response as the source of truth and bail if the server says no.
    @MainActor
    private func loadLocations() async {
        do {
            let response = try await APIClient.shared.getCloseFriendsLocations()
            guard response.sharingEnabled else {
                closeFriendLocations = []
                return
            }
            closeFriendLocations = response.friends
            recenterMap()
        } catch {
            // Keep last-loaded data on network errors. No UI state change.
        }
    }

    @MainActor
    private func enableSharing() async {
        isEnablingSharing = true
        enableError = nil
        do {
            try await APIClient.shared.updateLocationSharing(enabled: true)
            await authManager.fetchCurrentUser()
            // Kick an immediate presence heartbeat so the backend has a
            // UserLocation row to return before the first loadLocations
            // read. Without this nudge the user would stare at an empty
            // map for up to 60s (the LocationManager heartbeat cadence)
            // after toggling sharing on. Best-effort — swallow errors.
            if let coord = locationManager.userLocation {
                _ = try? await APIClient.shared.updatePresence(
                    latitude: coord.latitude,
                    longitude: coord.longitude
                )
            }
            await loadLocations()
        } catch let error as APIError {
            enableError = error.errorDescription
        } catch {
            enableError = "Failed to enable location sharing"
        }
        isEnablingSharing = false
    }

    private func isOut(friend: User) -> Bool {
        closeFriendPresences.contains { $0.userId == friend.backendId }
    }

    /// Fit the map to all visible pins plus the user's own location. Falls
    /// back to the user's location alone, or NYC if neither is available.
    private func recenterMap() {
        var coords: [CLLocationCoordinate2D] = closeFriendLocations.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        if let userCoord = locationManager.userLocation {
            coords.append(userCoord)
        }
        guard !coords.isEmpty else { return }

        let lats = coords.map { $0.latitude }
        let lons = coords.map { $0.longitude }
        let center = CLLocationCoordinate2D(
            latitude: (lats.min()! + lats.max()!) / 2,
            longitude: (lons.min()! + lons.max()!) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((lats.max()! - lats.min()!) * 1.6, 0.02),
            longitudeDelta: max((lons.max()! - lons.min()!) * 1.6, 0.02)
        )
        withAnimation(.easeInOut(duration: 0.6)) {
            cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
        }
    }
}

// MARK: - LocationPinView
//
// Map pin for a close friend's current location. Selected state expands to
// show full name + "last seen" label. Tapping the circle (Map's built-in
// selection) toggles the callout via `selectedFriendId`.

struct LocationPinView: View {
    let friend: CloseFriendLocation
    let isSelected: Bool

    private var initials: String {
        let first = friend.firstName.first.map(String.init) ?? ""
        let last = friend.lastName.first.map(String.init) ?? ""
        return (first + last).uppercased()
    }

    var body: some View {
        VStack(spacing: 4) {
            if isSelected {
                VStack(spacing: 2) {
                    Text("\(friend.firstName) \(friend.lastName)")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                    Text(Self.lastSeenLabel(from: friend.updatedAt))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 2)
                )
                .transition(.opacity.combined(with: .scale))
            }

            ZStack {
                Circle()
                    .fill(Color.tmOrange)
                    .frame(width: isSelected ? 46 : 38, height: isSelected ? 46 : 38)
                Circle()
                    .stroke(Color.white, lineWidth: 3)
                    .frame(width: isSelected ? 46 : 38, height: isSelected ? 46 : 38)
                Text(initials)
                    .font(isSelected ? .headline : .subheadline)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
            }
            .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)
        }
        .animation(.easeInOut(duration: 0.2), value: isSelected)
    }

    // Backend emits ISO-8601 with fractional seconds (e.g. "...147Z"), so
    // the formatter needs `.withFractionalSeconds` or parse returns nil.
    private static let iso8601: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let iso8601NoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func lastSeenLabel(from iso: String) -> String {
        let date = iso8601.date(from: iso) ?? iso8601NoFraction.date(from: iso)
        guard let date else { return "Recently" }
        let seconds = -date.timeIntervalSinceNow
        if seconds < 120 { return "Just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        return "\(hours)h ago"
    }
}

// MARK: - CloseFriendBubble

struct CloseFriendBubble: View {
    let user: User
    let isOut: Bool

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

                if isOut {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        .offset(x: 22, y: -22)
                }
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
        .environment(LocationManager.shared)
        .environment(AuthenticationManager.shared)
}
