//
//  SettingsView.swift
//  WhatsTheMove
//
//  Privacy (who sees your places), blocked people, location, account.
//

import SwiftUI

struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(LocationService.self) private var location

    @State private var visibility: ActivityVisibility = .friends
    @State private var errorMessage: String?
    @State private var confirmingSignOut = false
    @State private var showingDelete = false

    var body: some View {
        Form {
            Section {
                Picker("Who sees your saves and ratings", selection: $visibility) {
                    Text("Friends").tag(ActivityVisibility.friends)
                    Text("Only me").tag(ActivityVisibility.onlyMe)
                }
                .onChange(of: visibility) { _, value in save(value) }
            } header: {
                Text("Privacy")
            } footer: {
                Text(visibility == .friends
                     ? "Friends see places you saved and rated, and they shape friends' picks. Plans you make are always visible to friends."
                     : "Your places only shape your own picks. Friends don't see them. Plans you make are still visible to friends.")
            }

            Section {
                NavigationLink("Blocked people") { BlockedPeopleView() }
            }

            Section {
                LabeledContent("Location", value: locationStatus)
                if location.access == .denied || location.isApproximate {
                    Button("Open Settings") { location.openSettings() }
                }
            } footer: {
                Text("Used only while the app is open, to rank places near you. Never stored, never shared with friends.")
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(Color.wtmError) }
            }

            Section {
                Link("Place data © OpenStreetMap contributors", destination: AppConfig.attributionURL)
                Link("Place categories in part © Foursquare Labs, Inc. (Apache 2.0)", destination: AppConfig.foursquareLicenseURL)
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
            } header: {
                Text("About")
            }

            Section {
                Button("Sign out") { confirmingSignOut = true }
                Button("Delete account", role: .destructive) { showingDelete = true }
                    .foregroundStyle(Color.wtmError)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { visibility = session.me?.activityVisibility ?? .friends }
        .confirmationDialog("Sign out of WTM?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { session.signOut() }
        }
        .sheet(isPresented: $showingDelete) { DeleteAccountView() }
    }

    private var locationStatus: String {
        switch location.access {
        case .allowed: return location.isApproximate ? "Approximate" : "While using the app"
        case .denied: return "Off"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not asked yet"
        }
    }

    private func save(_ value: ActivityVisibility) {
        guard value != session.me?.activityVisibility else { return }
        Task {
            do {
                try await session.update(["activityVisibility": value.rawValue])
                errorMessage = nil
            } catch {
                errorMessage = APIError.from(error).message
                visibility = session.me?.activityVisibility ?? .friends
            }
        }
    }
}

struct BlockedPeopleView: View {
    @Environment(Session.self) private var session
    @State private var people: [Person] = []
    @State private var loaded = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if loaded && people.isEmpty {
                ContentUnavailableView("No one blocked", systemImage: "hand.raised", description: Text("People you block can't see you, and you won't see them."))
            }
            ForEach(people) { person in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.fullName)
                        Text("@\(person.handle)").font(.subheadline).foregroundStyle(Color.wtmSecondary)
                    }
                    Spacer()
                    Button("Unblock") { unblock(person) }
                        .buttonStyle(.secondary)
                }
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(Color.wtmError)
            }
        }
        .navigationTitle("Blocked")
        .task { await load() }
    }

    private func load() async {
        if let response: BlockedResponse = try? await APIClient.shared.get("users/me/blocks") {
            people = response.users
        }
        loaded = true
    }

    private func unblock(_ person: Person) {
        Task {
            do {
                try await APIClient.shared.send("DELETE", "users/\(person.id)/block")
                withAnimation { people.removeAll { $0.id == person.id } }
                session.noteListChange()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}

struct DeleteAccountView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This deletes your account, friends, saves, ratings and plans for good. It can't be undone.")
                }
                Section {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                } footer: {
                    Text("Enter your password to confirm.")
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Color.wtmError) }
                }
                Section {
                    Button(role: .destructive) {
                        delete()
                    } label: {
                        if isWorking { ProgressView() } else { Text("Delete my account") }
                    }
                    .disabled(password.isEmpty || isWorking)
                }
            }
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func delete() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await session.deleteAccount(password: password)
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}
