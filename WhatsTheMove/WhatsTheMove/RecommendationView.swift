//
//  RecommendationView.swift
//  WhatsTheMove
//

import SwiftUI
import MapKit

struct RecommendationView: View {

    // MARK: - State

    @State private var bars: [Bar] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var cameraPosition: MapCameraPosition = .automatic

    /// The bar the user last tapped — drives both the map camera and the
    /// highlighted card in the list.
    @State private var selectedBar: Bar?

    /// Friends currently checked in at bars, grouped by venueId. Powers the
    /// "N friends here" badge on each card.
    @State private var friendsByVenue: [String: [FriendPresence]] = [:]

    // MARK: - Dependencies

    @Environment(LocationManager.self) private var locationManager

    // MARK: - Body

    var body: some View {
        NavigationStack {
            // GeometryReader lets the map take a fixed proportion of the
            // screen height so it looks right on every device size.
            VStack(spacing: 0) {

                mapView
                    .frame(height: UIScreen.main.bounds.height * 0.45)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {

                        Text("Tonight's Picks")
                            .font(.title2)
                            .fontWeight(.bold)
                            .padding(.horizontal)
                            .padding(.top, 16)

                        barListContent
                            .padding(.bottom, 20)
                    }
                }
                .background(Color.white)
                .refreshable {
                    selectedBar = nil
                    await fetchRecommendations()
                }
            }
            .navigationTitle("For You")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                locationManager.requestPermission()
                await fetchRecommendations()
            }
        }
    }

    // MARK: - Map View

    private var mapView: some View {
        Map(position: $cameraPosition) {
            ForEach(bars) { bar in
                Marker(
                    bar.name,
                    coordinate: CLLocationCoordinate2D(
                        latitude: bar.latitude,
                        longitude: bar.longitude
                    )
                )
                .tint(bar.id == selectedBar?.id ? .blue : .tmOrange)
            }
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            MapCompass()
            MapUserLocationButton()
        }
    }

    // MARK: - Bar List Content

    @ViewBuilder
    private var barListContent: some View {
        if isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)

        } else if let error = errorMessage {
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

        } else {
            VStack(spacing: 12) {
                ForEach(bars) { bar in
                    BarCard(
                        bar: bar,
                        isSelected: bar.id == selectedBar?.id,
                        friendsHere: friendsByVenue[bar.id] ?? []
                    )
                        .onTapGesture {
                            centerMap(on: bar)
                        }
                }
            }
            .padding(.horizontal)
        }
    }

    // MARK: - Tap to Center

    private func centerMap(on bar: Bar) {
        // Tapping the already-selected bar resets to the full overview.
        if selectedBar?.id == bar.id {
            selectedBar = nil
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .region(computeRegion(for: bars))
            }
        } else {
            selectedBar = bar
            let closeRegion = MKCoordinateRegion(
                center: CLLocationCoordinate2D(
                    latitude: bar.latitude,
                    longitude: bar.longitude
                ),
                // ~800 m view — tight enough to see the street, loose enough
                // for context.
                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
            )
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .region(closeRegion)
            }
        }
    }

    // MARK: - Data Fetching

    @MainActor
        private func fetchRecommendations() async {
            isLoading = true
            errorMessage = nil

            do {
                // Pass the user's current location when available so the backend
                // can restrict candidates to within 3 miles.  If location hasn't
                // been granted yet (userLocation is nil), the backend falls back
                // to the full venue set — so the screen never shows empty.
                let coord = locationManager.userLocation
                let apiVenues = try await APIClient.shared.getRecommendations(
                    latitude: coord?.latitude,
                    longitude: coord?.longitude
                )
                bars = apiVenues.map { $0.toBar() }
                withAnimation(.easeInOut(duration: 0.6)) {
                    cameraPosition = .region(computeRegion(for: bars))
                }
                await fetchFriendPresence()
            } catch let error as APIError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = "Failed to load recommendations"
            }

            isLoading = false
        }

    @MainActor
    private func fetchFriendPresence() async {
        do {
            let response = try await APIClient.shared.getFriendsPresence()
            friendsByVenue = Dictionary(grouping: response.friends, by: { $0.venue.venueId })
        } catch {
            // Non-fatal — the recommendations still render, just without
            // social badges. Log and move on.
            print("Failed to load friend presence: \(error)")
            friendsByVenue = [:]
        }
    }

    // MARK: - Region Computation

    private func computeRegion(for bars: [Bar]) -> MKCoordinateRegion {
        guard !bars.isEmpty else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
                span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
            )
        }

        let lats = bars.map { $0.latitude }
        let lons = bars.map { $0.longitude }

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

// MARK: - BarCard

struct BarCard: View {
    let bar: Bar
    let isSelected: Bool
    let friendsHere: [FriendPresence]

    var body: some View {
        HStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bar.name)
                        .font(.headline)
                    Text(bar.address)
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    if !friendsHere.isEmpty {
                        FriendsHereBadge(friends: friendsHere)
                            .padding(.top, 2)
                    }
                }
                Spacer()
                Text("\(bar.matchPercentage)%")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(.tmOrange)
            }
            .padding()
        }
        .background(isSelected ? Color.tmOrange.opacity(0.06) : Color.white)
        .cornerRadius(12)
        .shadow(
            color: isSelected ? Color.tmOrange.opacity(0.15) : .black.opacity(0.05),
            radius: isSelected ? 8 : 5,
            x: 0, y: 2
        )
        // Subtle scale pop when selected.
        .scaleEffect(isSelected ? 1.02 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

// MARK: - FriendsHereBadge

struct FriendsHereBadge: View {
    let friends: [FriendPresence]

    private var label: String {
        friends.count == 1 ? "1 friend here" : "\(friends.count) friends here"
    }

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: -6) {
                ForEach(friends.prefix(3)) { friend in
                    Circle()
                        .fill(Color.tmOrange)
                        .frame(width: 18, height: 18)
                        .overlay(
                            Text(String(friend.firstName.prefix(1)))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                        )
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                }
            }
            Text(label)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(.tmOrange)
        }
    }
}

#Preview {
    RecommendationView()
        .environment(LocationManager.shared)
}
