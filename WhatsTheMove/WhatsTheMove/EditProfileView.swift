//
//  EditProfileView.swift
//  WhatsTheMove
//

import SwiftUI

struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthenticationManager.self) private var authManager

    @State private var firstName: String
    @State private var lastName: String
    @State private var handle: String
    @State private var age: String
    @State private var selectedCollege: String?
    @State private var showingCollegePicker = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var ageFieldFocused: Bool

    // Close Friends Map toggle state. `confirmedSharing` tracks the
    // server-truth value so we can revert the Toggle if the user cancels the
    // disable-confirmation alert. The onChange handler short-circuits when
    // `newValue == confirmedSharing` so the revert assignment doesn't
    // recursively re-fire the alert.
    @State private var locationSharingEnabled: Bool
    @State private var confirmedSharing: Bool
    @State private var showDisableConfirm = false
    @State private var sharingToggleError: String?

    init() {
        let profile = AuthenticationManager.shared.currentUser
        let displayName = profile?.displayName ?? ""
        let parts = displayName.split(separator: " ", maxSplits: 1)
        _firstName = State(initialValue: parts.count > 0 ? String(parts[0]) : "")
        _lastName = State(initialValue: parts.count > 1 ? String(parts[1]) : "")
        _handle = State(initialValue: profile?.username ?? "")
        _age = State(initialValue: profile.map { "\($0.age)" } ?? "")
        _selectedCollege = State(initialValue: profile?.college)
        let sharing = profile?.locationSharingEnabled ?? false
        _locationSharingEnabled = State(initialValue: sharing)
        _confirmedSharing = State(initialValue: sharing)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 16) {
                        FormField(title: "First Name", text: $firstName, placeholder: "First name")

                        FormField(title: "Last Name", text: $lastName, placeholder: "Last name")

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Handle")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            HStack {
                                Text("@")
                                    .foregroundColor(.gray)
                                TextField("username", text: $handle)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            .padding()
                            .background(Color.gray.opacity(0.1))
                            .cornerRadius(10)
                        }

                        FormField(
                            title: "Age",
                            text: $age,
                            placeholder: "22",
                            keyboardType: .numberPad
                        )
                        .focused($ageFieldFocused)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("College")
                                .font(.subheadline)
                                .fontWeight(.medium)

                            Button(action: { showingCollegePicker = true }) {
                                HStack {
                                    Text(selectedCollege ?? "Select college")
                                        .foregroundColor(selectedCollege == nil ? .gray : .primary)
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .foregroundColor(.gray)
                                }
                                .padding()
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(10)
                            }
                        }

                        Divider()
                            .padding(.vertical, 4)

                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(isOn: $locationSharingEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Share Location with Close Friends")
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text("Mutual — you share to see.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .tint(.tmOrange)

                            if let sharingToggleError {
                                Text(sharingToggleError)
                                    .font(.caption)
                                    .foregroundColor(.red)
                            }
                        }

                        if let error = errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                        }

                        Button(action: save) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .frame(maxWidth: .infinity)
                                    .padding()
                            } else {
                                Text("Save")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding()
                            }
                        }
                        .background(canSave ? Color.tmOrange : Color.gray)
                        .cornerRadius(12)
                        .disabled(!canSave || isSaving)
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 32)
                }
                .padding(.vertical, 20)
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.tmOrange)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { ageFieldFocused = false }
                        .foregroundColor(.tmOrange)
                }
            }
            .sheet(isPresented: $showingCollegePicker) {
                CollegePicker(selection: $selectedCollege)
            }
            .onChange(of: locationSharingEnabled) { _, newValue in
                // Short-circuits the revert-from-cancel path so we don't
                // recursively re-prompt.
                if newValue == confirmedSharing { return }
                if newValue {
                    // Turning on — apply immediately, no confirmation.
                    Task { await applySharing(true) }
                } else {
                    // Turning off — confirm first. The alert's Cancel button
                    // restores `locationSharingEnabled = confirmedSharing`.
                    showDisableConfirm = true
                }
            }
            .alert("Stop sharing location?", isPresented: $showDisableConfirm) {
                Button("Cancel", role: .cancel) {
                    locationSharingEnabled = confirmedSharing
                }
                Button("Turn Off", role: .destructive) {
                    Task { await applySharing(false) }
                }
            } message: {
                Text("You'll stop sharing your location and won't be able to see close friends on the map.")
            }
        }
    }

    @MainActor
    private func applySharing(_ enabled: Bool) async {
        sharingToggleError = nil
        do {
            try await APIClient.shared.updateLocationSharing(enabled: enabled)
            await authManager.fetchCurrentUser()
            confirmedSharing = enabled
        } catch let error as APIError {
            sharingToggleError = error.errorDescription
            locationSharingEnabled = confirmedSharing
        } catch {
            sharingToggleError = "Failed to update location sharing"
            locationSharingEnabled = confirmedSharing
        }
    }

    private var canSave: Bool {
        !firstName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !lastName.trimmingCharacters(in: .whitespaces).isEmpty &&
        handle.count >= 3 && handle.count <= 30 &&
        (Int(age) ?? 0) >= 18 &&
        selectedCollege != nil
    }

    private func save() {
        guard let ageInt = Int(age), ageInt >= 18 else {
            errorMessage = "Age must be 18 or older"
            return
        }
        guard !firstName.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "First name cannot be empty"
            return
        }
        guard !lastName.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "Last name cannot be empty"
            return
        }
        guard handle.count >= 3 && handle.count <= 30 else {
            errorMessage = "Handle must be 3–30 characters"
            return
        }

        isSaving = true
        errorMessage = nil

        Task {
            do {
                _ = try await APIClient.shared.updateProfile(
                    firstName: firstName.trimmingCharacters(in: .whitespaces),
                    lastName: lastName.trimmingCharacters(in: .whitespaces),
                    age: ageInt,
                    college: selectedCollege,
                    handle: handle
                )
                await authManager.fetchCurrentUser()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

#Preview {
    EditProfileView()
        .environment(AuthenticationManager.shared)
}
