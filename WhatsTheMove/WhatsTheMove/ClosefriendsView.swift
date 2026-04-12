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
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
            span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
        )
    )

    @Environment(LocationManager.self) private var locationManager

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                mapView
                    .frame(maxHeight: .infinity)

                closeFriendsPanel
            }
            .navigationTitle("Close Friends")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await loadAll()
            }
            .refreshable {
                await loadAll()
            }
        }
    }

    // MARK: - Map

    private var mapView: some View {
        Map(position: $cameraPosition) {
            ForEach(closeFriendPresences) { presence in
                Annotation(
                    presence.firstName,
                    coordinate: CLLocationCoordinate2D(
                        latitude: presence.venue.latitude,
                        longitude: presence.venue.longitude
                    )
                ) {
                    CloseFriendPin(firstName: presence.firstName, venueName: presence.venue.name)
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
                        Task { await loadAll() }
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
    private func loadAll() async {
        isLoading = true
        errorMessage = nil

        async let closeFriendsCall = APIClient.shared.getCloseFriends()
        async let friendsPresenceCall = APIClient.shared.getFriendsPresence()

        do {
            let cfResponse = try await closeFriendsCall
            closeFriends = cfResponse.closeFriends.map { $0.toUser() }

            // Filter friend presences down to the close-friends set so the map
            // only shows pins for the Close Friends tab's audience. Backend
            // intentionally returns all friends from /presence/friends; the
            // client-side join keeps the backend surface narrow.
            let presenceResponse = try? await friendsPresenceCall
            let closeFriendIds = Set(closeFriends.map { $0.backendId })
            closeFriendPresences = (presenceResponse?.friends ?? [])
                .filter { closeFriendIds.contains($0.userId) }

            recenterMap()
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "Failed to load close friends"
        }

        isLoading = false
    }

    private func isOut(friend: User) -> Bool {
        closeFriendPresences.contains { $0.userId == friend.backendId }
    }

    /// Fit the map to all visible pins plus the user's own location. Falls
    /// back to the user's location alone, or NYC if neither is available.
    private func recenterMap() {
        var coords: [CLLocationCoordinate2D] = closeFriendPresences.map {
            CLLocationCoordinate2D(latitude: $0.venue.latitude, longitude: $0.venue.longitude)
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

// MARK: - CloseFriendPin

struct CloseFriendPin: View {
    let firstName: String
    let venueName: String

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(Color.tmOrange)
                    .frame(width: 38, height: 38)
                Circle()
                    .stroke(Color.white, lineWidth: 3)
                    .frame(width: 38, height: 38)
                Text(String(firstName.prefix(1)))
                    .font(.headline)
                    .foregroundColor(.white)
            }
            .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)
            Text(venueName)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.85))
                .cornerRadius(4)
        }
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
}
