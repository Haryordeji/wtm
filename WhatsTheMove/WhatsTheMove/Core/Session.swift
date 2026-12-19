//
//  Session.swift
//  WhatsTheMove
//
//  Who's signed in and the reference data every screen needs (vibes, areas).
//  Injected app-wide with .environment(session).
//

import Foundation
import Observation

@MainActor
@Observable
final class Session {
    enum Phase: Equatable {
        case launching
        case signedOut
        case onboarding
        case ready
    }

    private(set) var phase: Phase = .launching
    private(set) var me: Me?
    private(set) var meta: Meta?
    /// Bumped when something changes that other tabs show (a plan, a save, a rating).
    private(set) var changeCounter = 0
    /// Bumped when what Tonight ranks on, or who it names, changes elsewhere:
    /// vibes, favorites, friends, blocks. Tonight reloads its list for these;
    /// saves and hides it applies in place.
    private(set) var listCounter = 0

    private let api = APIClient.shared

    init() {
        api.onUnauthorized = { [weak self] in self?.signOut() }
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        #if DEBUG
        if let token = DebugLaunch.token { KeychainStore.saveToken(token) }
        #endif
        guard let token = KeychainStore.token() else {
            phase = .signedOut
            return
        }
        api.token = token
        do {
            let response: MeResponse = try await api.get("users/me")
            me = response.user
            await loadMeta()
            phase = response.user.onboarded ? .ready : .onboarding
        } catch let error as APIError where error.status == 401 {
            signOut()
        } catch {
            // Offline at launch: keep the token and let screens show their own errors.
            phase = .ready
            await loadMeta()
        }
    }

    func loadMeta() async {
        if meta != nil { return }
        meta = try? await api.get("meta")
    }

    func signIn(phone: String, password: String) async throws {
        let response: AuthResponse = try await api.send("POST", "auth/login", body: [
            "phoneNumber": phone,
            "password": password,
        ])
        await start(with: response)
    }

    func signUp(firstName: String, lastName: String, handle: String, phone: String, password: String, birthDate: Date) async throws {
        let response: AuthResponse = try await api.send("POST", "auth/register", body: [
            "firstName": firstName,
            "lastName": lastName,
            "handle": handle,
            "phoneNumber": phone,
            "password": password,
            "birthDate": Self.dayFormatter.string(from: birthDate),
        ])
        await start(with: response)
    }

    private func start(with response: AuthResponse) async {
        KeychainStore.saveToken(response.token)
        api.token = response.token
        me = response.user
        await loadMeta()
        phase = response.user.onboarded ? .ready : .onboarding
    }

    func signOut() {
        KeychainStore.deleteToken()
        api.token = nil
        SeenPicks.clear()
        EventLogger.shared.clear()
        me = nil
        phase = .signedOut
        UserDefaults.standard.removeObject(forKey: "tonight.areaSlug")
    }

    func deleteAccount(password: String) async throws {
        try await api.send("DELETE", "users/me", body: ["password": password])
        signOut()
    }

    // MARK: - Profile

    func refreshMe() async {
        if let response: MeResponse = try? await api.get("users/me") { me = response.user }
    }

    func update(_ fields: JSONBody) async throws {
        let response: MeResponse = try await api.send("PATCH", "users/me", body: fields)
        me = response.user
    }

    func finishOnboarding() async throws {
        try await update(["onboarded": true])
        phase = .ready
    }

    /// Something changed that other screens may show.
    func noteChange() {
        changeCounter += 1
    }

    /// Something changed that Tonight's picks or reasons depend on.
    func noteListChange() {
        listCounter += 1
        noteChange()
    }

    // MARK: - Helpers

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
