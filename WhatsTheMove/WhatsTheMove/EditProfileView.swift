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

    init() {
        let profile = AuthenticationManager.shared.currentUser
        let displayName = profile?.displayName ?? ""
        let parts = displayName.split(separator: " ", maxSplits: 1)
        _firstName = State(initialValue: parts.count > 0 ? String(parts[0]) : "")
        _lastName = State(initialValue: parts.count > 1 ? String(parts[1]) : "")
        _handle = State(initialValue: profile?.username ?? "")
        _age = State(initialValue: profile.map { "\($0.age)" } ?? "")
        _selectedCollege = State(initialValue: profile?.college)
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
