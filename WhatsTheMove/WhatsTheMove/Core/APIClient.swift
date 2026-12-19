//
//  APIClient.swift
//  WhatsTheMove
//
//  Every request goes through here. The API speaks camelCase JSON with ISO 8601
//  dates and returns errors as { error: { message, code } }. Models decode
//  straight from responses (Models.swift): the API is shaped for this app.
//  Location rides in the X-WTM-Location header, rounded to about 100 m, never in
//  the URL (DECISIONS D-012).
//

import Foundation
import CoreLocation

struct APIError: LocalizedError, Equatable {
    let status: Int
    let code: String
    let message: String

    var errorDescription: String? { message }

    static let offline = APIError(status: 0, code: "OFFLINE", message: "Can't reach WTM right now. Check your connection and try again.")
    static let unexpected = APIError(status: 0, code: "UNEXPECTED", message: "Something went wrong. Try again.")

    static func from(_ error: Error) -> APIError {
        if let api = error as? APIError { return api }
        if error is URLError { return .offline }
        return .unexpected
    }
}

/// A JSON body. Nil values are dropped.
typealias JSONBody = [String: Any?]

@MainActor
final class APIClient {
    static let shared = APIClient()

    /// Set by Session. Sent as a bearer token.
    var token: String?
    /// Called when the server rejects the token (expired, or the account is gone).
    var onUnauthorized: (() -> Void)?

    private let urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = APIClient.isoFractional.date(from: string) ?? APIClient.isoPlain.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(string)")
        }
        return decoder
    }()

    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private init() {}

    // MARK: - Public

    func get<T: Decodable>(_ path: String, query: [String: String?] = [:], near location: CLLocationCoordinate2D? = nil, headers: [String: String] = [:]) async throws -> T {
        let data = try await perform("GET", path, query: query, body: nil, location: location, headers: headers)
        return try decode(data)
    }

    func send<T: Decodable>(_ method: String, _ path: String, body: JSONBody? = nil, near location: CLLocationCoordinate2D? = nil) async throws -> T {
        let data = try await perform(method, path, query: [:], body: body, location: location)
        return try decode(data)
    }

    /// For endpoints that answer 204 or whose body we don't need.
    func send(_ method: String, _ path: String, body: JSONBody? = nil) async throws {
        _ = try await perform(method, path, query: [:], body: body, location: nil)
    }

    /// Public, no login: the oldest app version the server still supports.
    func minimumAppVersion() async -> String? {
        struct Status: Decodable { let minAppVersion: String }
        guard let data = try? await perform("GET", "status", query: [:], body: nil, location: nil),
              let status = try? decoder.decode(Status.self, from: data) else { return nil }
        return status.minAppVersion
    }

    // MARK: - Internals

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            #if DEBUG
            print("Decode \(T.self) failed: \(error)")
            #endif
            throw APIError.unexpected
        }
    }

    private func perform(_ method: String, _ path: String, query: [String: String?], body: JSONBody?, location: CLLocationCoordinate2D?, headers: [String: String] = [:]) async throws -> Data {
        var url = AppConfig.apiBaseURL.appending(path: "api").appending(path: "v1")
        for part in path.split(separator: "/") { url.append(path: String(part)) }
        if !query.isEmpty {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            components.queryItems = query.compactMap { key, value in value.map { URLQueryItem(name: key, value: $0) } }
                .sorted { $0.name < $1.name }
            url = components.url!
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let location {
            let value = String(format: "%.3f,%.3f", location.latitude, location.longitude)
            request.setValue(value, forHTTPHeaderField: "X-WTM-Location")
        }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let clean = body.compactMapValues { $0.flatMap(Self.unwrap) }
            request.httpBody = try JSONSerialization.data(withJSONObject: clean)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.offline
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let envelope = try? decoder.decode(ErrorEnvelope.self, from: data)
            let error = APIError(
                status: status,
                code: envelope?.error.code ?? "HTTP_\(status)",
                message: envelope?.error.message ?? APIError.unexpected.message
            )
            if status == 401, token != nil { onUnauthorized?() }
            throw error
        }
        return data
    }

    /// Optionals inside Any (a String? stored in a JSONBody) become their value or nil,
    /// so JSONSerialization never sees an Optional.
    private static func unwrap(_ value: Any) -> Any? {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return value }
        return mirror.children.first.flatMap { unwrap($0.value) }
    }

    private struct ErrorEnvelope: Decodable {
        struct Body: Decodable {
            let message: String
            let code: String?
        }
        let error: Body
    }
}
