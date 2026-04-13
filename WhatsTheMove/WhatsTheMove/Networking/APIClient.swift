//
//  APIClient.swift
//  WhatsTheMove
//
//  Main networking layer for API communication
//

import Foundation

enum APIError: Error, LocalizedError {
    case invalidURL
    case networkError(Error)
    case invalidResponse
    case serverError(String, String) // message, code
    case decodingError(Error)
    case unauthorized
    case notFound
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidResponse:
            return "Invalid response from server"
        case .serverError(let message, _):
            return message
        case .decodingError(let error):
            return "Failed to decode response: \(error.localizedDescription)"
        case .unauthorized:
            return "Unauthorized. Please login again."
        case .notFound:
            return "Resource not found"
        }
    }
}

// MARK: - Error Response Model
private struct APIErrorResponse: Codable {
    struct ErrorDetail: Codable {
        let message: String
        let code: String
    }
    let error: ErrorDetail
}

class APIClient {
    
    static let shared = APIClient()
    
    // MARK: - Configuration
    
    // Change this to your computer's local IP when testing on physical device
    // Find your IP: System Settings > Network > Your Connection > Details > IP Address
    private let baseURL = "http://localhost:3000/api"
    
    private let decoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }() as JSONDecoder
    
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        return encoder
    }()
    
    private init() {}
    
    // MARK: - Generic Request Method
    
    private func request<T: Codable>(
        endpoint: String,
        method: String = "GET",
        body: Encodable? = nil,
        requiresAuth: Bool = true
    ) async throws -> T {
        
        guard let url = URL(string: baseURL + endpoint) else {
            throw APIError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // Add auth token if required
        if requiresAuth {
            guard let token = KeychainHelper.shared.getToken() else {
                throw APIError.unauthorized
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        
        // Add body if present
        if let body = body {
            request.httpBody = try encoder.encode(body)
        }
        
        // Make request
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        
        // Handle different status codes
        switch httpResponse.statusCode {
        case 200...299:
            // Success - decode response
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                print("Decoding error: \(error)")
                print("Response data: \(String(data: data, encoding: .utf8) ?? "nil")")
                throw APIError.decodingError(error)
            }
            
        case 401:
            // Unauthorized - clear token
            _ = KeychainHelper.shared.deleteToken()
            throw APIError.unauthorized
            
        case 404:
            throw APIError.notFound
            
        case 400...499, 500...599:
            // Try to parse error response
            if let errorResponse = try? decoder.decode(APIErrorResponse.self, from: data) {
                throw APIError.serverError(errorResponse.error.message, errorResponse.error.code)
            } else {
                throw APIError.serverError("Server error: \(httpResponse.statusCode)", "HTTP_\(httpResponse.statusCode)")
            }
            
        default:
            throw APIError.invalidResponse
        }
    }
    
    // MARK: - Authentication
    
    func register(
        phoneNumber: String,
        password: String,
        handle: String,
        firstName: String,
        lastName: String,
        age: Int,
        college: String
    ) async throws -> AuthResponse {
        let body = RegisterRequest(
            phoneNumber: phoneNumber,
            password: password,
            handle: handle,
            firstName: firstName,
            lastName: lastName,
            age: age,
            college: college
        )
        
        let response: AuthResponse = try await request(
            endpoint: "/auth/register",
            method: "POST",
            body: body,
            requiresAuth: false
        )
        
        // Save token
        _ = KeychainHelper.shared.saveToken(response.token)
        
        return response
    }
    
    func login(phoneNumber: String, password: String) async throws -> AuthResponse {
        let body = LoginRequest(phoneNumber: phoneNumber, password: password)
        
        let response: AuthResponse = try await request(
            endpoint: "/auth/login",
            method: "POST",
            body: body,
            requiresAuth: false
        )
        
        // Save token
        _ = KeychainHelper.shared.saveToken(response.token)
        
        return response
    }
    
    func logout() {
        _ = KeychainHelper.shared.deleteToken()
    }
    
    // MARK: - User Profile
    
    func getCurrentUser() async throws -> APIUser {
        return try await request(endpoint: "/users/me")
    }
    
    func updateProfile(
        firstName: String? = nil,
        lastName: String? = nil,
        age: Int? = nil,
        college: String? = nil,
        handle: String? = nil,
        industry: String? = nil,
        neighborhood: String? = nil,
        locationSharingEnabled: Bool? = nil
    ) async throws -> APIUser {
        let body = UpdateProfileRequest(
            firstName: firstName,
            lastName: lastName,
            age: age,
            college: college,
            handle: handle,
            industry: industry,
            neighborhood: neighborhood,
            locationSharingEnabled: locationSharingEnabled
        )

        return try await request(
            endpoint: "/users/me",
            method: "PUT",
            body: body
        )
    }

    // Convenience wrapper around updateProfile for the Close Friends Map
    // toggle. Goes through the existing PUT /users/me path — no separate
    // endpoint. Discards the returned APIUser since the caller will refresh
    // authManager.currentUser right after anyway.
    func updateLocationSharing(enabled: Bool) async throws {
        _ = try await updateProfile(locationSharingEnabled: enabled)
    }
    
    func searchUsers(query: String) async throws -> [APIUserWithStatus] {
        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let response: SearchUsersResponse = try await request(endpoint: "/users/search?q=\(encodedQuery)")
        return response.users
    }
    
    func getUserById(_ userId: String) async throws -> APIUserWithStatus {
        return try await request(endpoint: "/users/\(userId)")
    }
    
    // MARK: - Friends
    
    func getFriends() async throws -> FriendsResponse {
        return try await request(endpoint: "/friends")
    }
    
    func sendFriendRequest(userId: String) async throws -> FriendRequestResponse {
        let body = FriendRequestRequest(userId: userId)
        return try await request(
            endpoint: "/friends/request",
            method: "POST",
            body: body
        )
    }
    
    func acceptFriendRequest(friendshipId: String) async throws -> FriendshipActionResponse {
        return try await request(
            endpoint: "/friends/accept/\(friendshipId)",
            method: "POST"
        )
    }
    
    func deleteFriendship(friendshipId: String) async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await request(
            endpoint: "/friends/\(friendshipId)",
            method: "DELETE"
        )
    }
    
    // MARK: - Close Friends
    
    func getCloseFriends() async throws -> CloseFriendsResponse {
        return try await request(endpoint: "/close-friends")
    }
    
    func sendCloseFriendRequest(userId: String) async throws -> CloseFriendRequestResponse {
        let body = FriendRequestRequest(userId: userId)
        return try await request(
            endpoint: "/close-friends/request",
            method: "POST",
            body: body
        )
    }
    
    func acceptCloseFriendRequest(closeFriendshipId: String) async throws -> FriendshipActionResponse {
        return try await request(
            endpoint: "/close-friends/accept/\(closeFriendshipId)",
            method: "POST"
        )
    }
    
    func deleteCloseFriendship(closeFriendshipId: String) async throws {
        struct EmptyResponse: Codable {}
        let _: EmptyResponse = try await request(
            endpoint: "/close-friends/\(closeFriendshipId)",
            method: "DELETE"
        )
    }

    // GET /api/close-friends/locations
    //
    // Backend returns 403 SHARING_DISABLED when the requester has
    // locationSharingEnabled=false (the all-or-nothing rule — if you don't
    // share, you don't see). The UI needs to distinguish that specific case
    // from a transient network failure, so we catch the 403 here and return
    // a synthetic "sharing disabled" response instead of throwing. Any
    // other error (network, 500, 401) still propagates as APIError.
    func getCloseFriendsLocations() async throws -> CloseFriendsLocationResponse {
        do {
            return try await request(endpoint: "/close-friends/locations")
        } catch let APIError.serverError(_, code) where code == "SHARING_DISABLED" {
            return CloseFriendsLocationResponse(sharingEnabled: false, friends: [])
        }
    }
    
    // MARK: - Venues

    func getRecommendations(
        latitude: Double? = nil,
        longitude: Double? = nil,
        limit: Int? = nil
    ) async throws -> [APIRecommendedVenue] {
        var params: [String] = []
        if let lat = latitude, let lng = longitude {
            params.append("lat=\(lat)")
            params.append("lng=\(lng)")
        }
        if let limit = limit {
            params.append("limit=\(limit)")
        }
        let endpoint = "/venues/recommendations" + (params.isEmpty ? "" : "?" + params.joined(separator: "&"))

        let response: RecommendationsResponse = try await request(endpoint: endpoint)
        return response.venues
    }

    func searchVenues(query: String) async throws -> [APIVenue] {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let response: VenuesResponse = try await request(endpoint: "/venues/search?q=\(encoded)")
        return response.venues
    }

    // MARK: - Preferences

    // Throws APIError.notFound when the user hasn't completed the flow yet.
    func getPreferences() async throws -> APIPreferences {
        return try await request(endpoint: "/preferences")
    }

    func updatePreferences(responses: [String: String]) async throws -> APIPreferences {
        let body = UpdatePreferencesRequest(responses: responses)
        return try await request(
            endpoint: "/preferences",
            method: "PUT",
            body: body
        )
    }

    // MARK: - Favorite Bars

    func getFavoriteBars() async throws -> [APIFavoriteBar] {
        let response: FavoritesResponse = try await request(endpoint: "/favorite-bars")
        return response.favorites
    }

    func updateFavoriteBars(_ favorites: [FavoriteBarInput]) async throws -> [APIFavoriteBar] {
        let body = UpdateFavoritesRequest(favorites: favorites)
        let response: FavoritesResponse = try await request(
            endpoint: "/favorite-bars",
            method: "PUT",
            body: body
        )
        return response.favorites
    }

    // MARK: - Presence

    func updatePresence(latitude: Double, longitude: Double) async throws -> CurrentVenueResponse {
        let body = PresenceUpdateRequest(latitude: latitude, longitude: longitude)
        return try await request(
            endpoint: "/presence/update",
            method: "POST",
            body: body
        )
    }

    func getVenuePresence(venueId: String) async throws -> VenuePresenceResponse {
        return try await request(endpoint: "/presence/venue/\(venueId)")
    }

    func getFriendsPresence() async throws -> FriendsPresenceResponse {
        return try await request(endpoint: "/presence/friends")
    }
}

// MARK: - Testing Helper

#if DEBUG
extension APIClient {
    func testConnection() async -> Bool {
        // Try a simple health check
        guard let url = URL(string: baseURL.replacingOccurrences(of: "/api", with: "/health")) else {
            return false
        }
        
        do {
            let (_, response) = try await URLSession.shared.data(from: url)
            if let httpResponse = response as? HTTPURLResponse {
                return httpResponse.statusCode == 200
            }
            return false
        } catch {
            print("Connection test failed: \(error)")
            return false
        }
    }
}
#endif
