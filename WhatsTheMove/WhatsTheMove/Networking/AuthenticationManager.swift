//
//  AuthenticationManager.swift
//  WhatsTheMove
//
//  Manages authentication state and current user
//

import Foundation
import Observation

@Observable
class AuthenticationManager {
    
    static let shared = AuthenticationManager()
    
    // MARK: - State
    
    var isAuthenticated: Bool = false
    var currentUser: UserProfile?
    var isLoading: Bool = false
    var errorMessage: String?
    // nil = unknown (not yet checked), false = missing, true = completed.
    // Drives the profile-completion full-screen cover on app launch.
    var preferencesCompleted: Bool? = nil
    
    private init() {
        // Check if user has a saved token
        checkAuthStatus()
    }
    
    // MARK: - Check Auth Status
    
    func checkAuthStatus() {
        isAuthenticated = KeychainHelper.shared.hasToken()
        
        if isAuthenticated {
            // Fetch current user profile
            Task {
                await fetchCurrentUser()
            }
        }
    }
    
    // MARK: - Fetch Current User
    
    @MainActor
    func fetchCurrentUser() async {
        do {
            let apiUser = try await APIClient.shared.getCurrentUser()
            currentUser = apiUser.toUserProfile()
        } catch {
            print("Failed to fetch current user: \(error)")
            // If unauthorized, logout
            if case APIError.unauthorized = error {
                logout()
            }
        }
    }
    
    // MARK: - Register
    
    @MainActor
    func register(
        phoneNumber: String,
        password: String,
        handle: String,
        firstName: String,
        lastName: String,
        age: Int,
        college: String
    ) async -> Bool {
        
        isLoading = true
        errorMessage = nil
        
        do {
            let response = try await APIClient.shared.register(
                phoneNumber: phoneNumber,
                password: password,
                handle: handle,
                firstName: firstName,
                lastName: lastName,
                age: age,
                college: college
            )
            
            // Update state
            currentUser = response.user.toUserProfile()
            isAuthenticated = true
            isLoading = false
            return true
            
        } catch let error as APIError {
            errorMessage = error.errorDescription
            isLoading = false
            return false
        } catch {
            errorMessage = "Registration failed: \(error.localizedDescription)"
            isLoading = false
            return false
        }
    }
    
    // MARK: - Login
    
    @MainActor
    func login(phoneNumber: String, password: String) async -> Bool {
        isLoading = true
        errorMessage = nil
        
        do {
            let response = try await APIClient.shared.login(
                phoneNumber: phoneNumber,
                password: password
            )
            
            // Update state
            currentUser = response.user.toUserProfile()
            isAuthenticated = true
            isLoading = false
            return true
            
        } catch let error as APIError {
            errorMessage = error.errorDescription
            isLoading = false
            return false
        } catch {
            errorMessage = "Login failed: \(error.localizedDescription)"
            isLoading = false
            return false
        }
    }
    
    // MARK: - Logout
    
    @MainActor
    func logout() {
        APIClient.shared.logout()
        LocationManager.shared.stopPresenceMonitoring()
        isAuthenticated = false
        currentUser = nil
        errorMessage = nil
        preferencesCompleted = nil
    }

    // MARK: - Preference completion gate

    @MainActor
    func checkPreferencesStatus() async {
        do {
            _ = try await APIClient.shared.getPreferences()
            preferencesCompleted = true
        } catch APIError.notFound {
            preferencesCompleted = false
        } catch APIError.unauthorized {
            logout()
        } catch {
            // Leave as unknown on transient errors so we don't force the user into
            // the completion flow when the server happens to be unreachable.
            print("checkPreferencesStatus failed: \(error)")
        }
    }

    @MainActor
    func markPreferencesCompleted() {
        preferencesCompleted = true
    }
    
    // MARK: - Clear Error
    
    func clearError() {
        errorMessage = nil
    }
}
