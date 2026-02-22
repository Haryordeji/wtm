//
//  RegisterView.swift
//  WhatsTheMove
//
//  Registration screen
//

import SwiftUI

struct RegisterView: View {
    @State private var phoneNumber = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var handle = ""
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var age = ""
    @State private var college = ""
    @State private var selectedCollege: String?
    @State private var showingCollegePicker = false
    
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthenticationManager.self) private var authManager
    
    // List of common colleges - you can expand this
    private let colleges = [
        "Princeton", "Harvard", "Yale", "Columbia", "MIT",
        "Stanford", "Penn", "Cornell", "Brown", "Dartmouth",
        "Duke", "Northwestern", "Vanderbilt", "Rice", "Notre Dame",
        "UC Berkeley", "UCLA", "USC", "NYU", "Boston University"
    ].sorted()
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Header
                    VStack(spacing: 4) {
                        Text("Create Account")
                            .font(.title)
                            .fontWeight(.bold)
                        Text("Join What's The Move")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }
                    .padding(.top, 20)
                    
                    // Form Fields
                    VStack(spacing: 16) {
                        // Phone Number
                        FormField(
                            title: "Phone Number",
                            text: $phoneNumber,
                            placeholder: "1234567890",
                            keyboardType: .phonePad
                        )
                        
                        // Handle
                        FormField(
                            title: "Handle",
                            text: $handle,
                            placeholder: "username",
                            autocapitalization: .never
                        )
                        .onChange(of: handle) { oldValue, newValue in
                            // Remove spaces and special characters
                            handle = newValue.filter { $0.isLetter || $0.isNumber || $0 == "_" }
                        }
                        
                        // First Name
                        FormField(
                            title: "First Name",
                            text: $firstName,
                            placeholder: "John"
                        )
                        
                        // Last Name
                        FormField(
                            title: "Last Name",
                            text: $lastName,
                            placeholder: "Doe"
                        )
                        
                        // Age
                        FormField(
                            title: "Age",
                            text: $age,
                            placeholder: "22",
                            keyboardType: .numberPad
                        )
                        
                        // College Picker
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
                        
                        // Password
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Password")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            
                            SecureField("Enter password", text: $password)
                                .padding()
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(10)
                        }
                        
                        // Confirm Password
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Confirm Password")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            
                            SecureField("Re-enter password", text: $confirmPassword)
                                .padding()
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(10)
                            
                            if !confirmPassword.isEmpty && password != confirmPassword {
                                Text("Passwords don't match")
                                    .font(.caption)
                                    .foregroundColor(.red)
                            }
                        }
                        
                        // Validation Messages
                        if !validationMessage.isEmpty {
                            Text(validationMessage)
                                .font(.caption)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                        }
                        
                        // Error Message
                        if let error = authManager.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                        }
                        
                        // Register Button
                        Button(action: register) {
                            if authManager.isLoading {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .frame(maxWidth: .infinity)
                                    .padding()
                            } else {
                                Text("Create Account")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding()
                            }
                        }
                        .background(canRegister ? Color.tmOrange : Color.gray)
                        .cornerRadius(12)
                        .disabled(!canRegister || authManager.isLoading)
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 32)
                }
                .padding(.bottom, 40)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(.tmOrange)
                }
            }
            .sheet(isPresented: $showingCollegePicker) {
                CollegePicker(colleges: colleges, selection: $selectedCollege)
            }
        }
    }
    
    private var canRegister: Bool {
        !phoneNumber.isEmpty &&
        !password.isEmpty &&
        !confirmPassword.isEmpty &&
        password == confirmPassword &&
        !handle.isEmpty &&
        handle.count >= 3 &&
        !firstName.isEmpty &&
        !lastName.isEmpty &&
        !age.isEmpty &&
        (Int(age) ?? 0) >= 18 &&
        selectedCollege != nil &&
        validationMessage.isEmpty
    }
    
    private var validationMessage: String {
        if !handle.isEmpty && handle.count < 3 {
            return "Handle must be at least 3 characters"
        }
        if !age.isEmpty && (Int(age) ?? 0) < 18 {
            return "You must be at least 18 years old"
        }
        if !password.isEmpty && password.count < 6 {
            return "Password must be at least 6 characters"
        }
        return ""
    }
    
    private func register() {
        guard let ageInt = Int(age), let college = selectedCollege else { return }
        
        Task {
            let success = await authManager.register(
                phoneNumber: phoneNumber,
                password: password,
                handle: handle,
                firstName: firstName,
                lastName: lastName,
                age: ageInt,
                college: college
            )
            
            if success {
                dismiss()
            }
        }
    }
}

// MARK: - Form Field Component

struct FormField: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .words
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
            
            TextField(placeholder, text: $text)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(autocapitalization)
                .autocorrectionDisabled()
                .padding()
                .background(Color.gray.opacity(0.1))
                .cornerRadius(10)
        }
    }
}

// MARK: - College Picker

struct CollegePicker: View {
    let colleges: [String]
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    
    var filteredColleges: [String] {
        if searchText.isEmpty {
            return colleges
        }
        return colleges.filter { $0.localizedCaseInsensitiveContains(searchText) }
    }
    
    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredColleges, id: \.self) { college in
                    Button(action: {
                        selection = college
                        dismiss()
                    }) {
                        HStack {
                            Text(college)
                                .foregroundColor(.primary)
                            Spacer()
                            if selection == college {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.tmOrange)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search colleges")
            .navigationTitle("Select College")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(.tmOrange)
                }
            }
        }
    }
}

#Preview {
    RegisterView()
        .environment(AuthenticationManager.shared)
}
//
//  RegisterView.swift
//  WhatsTheMove
//
//  Created by Ayodeji Ogunsanya on 2/1/26.
//

