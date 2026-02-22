//
//  RecommendationView.swift
//  WhatsTheMove
//
//  Displays a live MapKit map pinning all recommended bars, plus the user's
//  location.  The list of bar cards beneath the map is unchanged.
//

import SwiftUI
import MapKit

struct RecommendationView: View {

    // MARK: - State

    @State private var bars: [Bar] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    /// Drives the MapKit camera.  Starts at .automatic so the map renders
    /// instantly; gets updated to a computed bounding region once bars load.
    @State private var cameraPosition: MapCameraPosition = .automatic

    // MARK: - Dependencies

    @Environment(LocationManager.self) private var locationManager

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                // ── Map ──────────────────────────────────────────────────────
                mapView
                    .frame(height: 280)
                    .ignoresSafeArea(edges: .top)

                // ── Bar list ─────────────────────────────────────────────────
                barList
                    .background(Color.white)
            }
            .navigationTitle("For You")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                // Kick off location + data fetch in parallel.
                locationManager.requestPermission()
                await fetchRecommendations()
            }
            .refreshable {
                await fetchRecommendations()
            }
        }
    }

    // MARK: - Map View

    private var mapView: some View {
        Map(position: $cameraPosition) {

            // One orange pin per recommended bar.
            ForEach(bars) { bar in
                Marker(
                    bar.name,
                    coordinate: CLLocationCoordinate2D(
                        latitude: bar.latitude,
                        longitude: bar.longitude
                    )
                )
                .tint(Color.tmOrange)
            }

            // Built-in blue dot for the user's location.
            // Renders automatically once Core Location permission is granted;
            // invisible until then — no extra if-checks needed.
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .realistic))
        // Compact controls so the pins stay visible on a 280 pt tall map.
        .mapControls {
            MapCompass()
            MapUserLocationButton()
        }
    }

    // MARK: - Bar List

    private var barList: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tonight's Picks")
                .font(.title2)
                .fontWeight(.bold)
                .padding(.horizontal)
                .padding(.top, 16)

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
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(bars) { bar in
                            BarCard(bar: bar)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    // MARK: - Data Fetching

    @MainActor
    private func fetchRecommendations() async {
        isLoading = true
        errorMessage = nil

        do {
            let apiVenues = try await APIClient.shared.getRecommendations()
            bars = apiVenues.map { $0.toBar() }

            // Animate the camera to frame all pins once we have real data.
            withAnimation(.easeInOut(duration: 0.6)) {
                cameraPosition = .region(computeRegion(for: bars))
            }
        } catch let error as APIError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "Failed to load recommendations"
        }

        isLoading = false
    }

    // MARK: - Region Computation

    /// Returns a coordinate region that fits all bar pins with comfortable
    /// padding.  Falls back to a sensible default when the array is empty.
    private func computeRegion(for bars: [Bar]) -> MKCoordinateRegion {
        guard !bars.isEmpty else {
            // Default: zoomed-out view centered on New York — adjust as needed
            // once you know your typical seed-data geography.
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
                span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
            )
        }

        let lats = bars.map { $0.latitude }
        let lons = bars.map { $0.longitude }

        let minLat = lats.min()!
        let maxLat = lats.max()!
        let minLon = lons.min()!
        let maxLon = lons.max()!

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )

        // 1.6× padding so pins aren't clipped at the map edges.
        // The max(…, 0.01) floor prevents an absurdly tight zoom when all
        // bars cluster at the exact same coordinate.
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.6, 0.01),
            longitudeDelta: max((maxLon - minLon) * 1.6, 0.01)
        )

        return MKCoordinateRegion(center: center, span: span)
    }
}

// MARK: - BarCard Component (unchanged)

struct BarCard: View {
    let bar: Bar

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(bar.name)
                    .font(.headline)
                Text(bar.address)
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
            Spacer()
            Text("\(bar.matchPercentage)%")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(.tmOrange)
        }
        .padding()
        .background(Color.white)
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

#Preview {
    RecommendationView()
        .environment(LocationManager.shared)
}
