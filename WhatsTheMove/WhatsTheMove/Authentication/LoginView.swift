//
//  LoginView.swift
//  WhatsTheMove
//
//  Login screen
//

import SwiftUI

struct LoginView: View {
    @State private var phoneNumber = ""
    @State private var password = ""
    @State private var showingRegister = false
    @State private var showPassword = false
    
    @Environment(AuthenticationManager.self) private var authManager
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // Logo/Title
                VStack(spacing: 8) {
                    Text("What's The Move")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .foregroundColor(.tmOrange)
                    
                    Text("Find your people, find your place")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                }
                .padding(.top, 60)
                .padding(.bottom, 40)
                
                // Form
                VStack(spacing: 16) {
                    // Phone Number
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Phone Number")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        
                        TextField("1234567890", text: $phoneNumber)
                            .keyboardType(.phonePad)
                            .textContentType(.telephoneNumber)
                            .padding()
                            .background(Color.gray.opacity(0.1))
                            .cornerRadius(10)
                            .onChange(of: phoneNumber) { _, _ in authManager.clearError() }
                    }
                    
                    // Password
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Password")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        HStack {
                            if showPassword {
                                TextField("Enter password", text: $password)
                                    .textContentType(.password)
                                    .onSubmit { login() }
                                    .onChange(of: password) { _, _ in authManager.clearError() }
                            } else {
                                SecureField("Enter password", text: $password)
                                    .textContentType(.password)
                                    .onSubmit { login() }
                                    .onChange(of: password) { _, _ in authManager.clearError() }
                            }
                            Button(action: { showPassword.toggle() }) {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundColor(.gray)
                            }
                        }
                        .padding()
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(10)
                    }
                    
                    // Error Message
                    if let error = authManager.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                    }
                    
                    // Login Button
                    Button(action: login) {
                        if authManager.isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .frame(maxWidth: .infinity)
                                .padding()
                        } else {
                            Text("Login")
                                .font(.headline)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                    }
                    .background(canLogin ? Color.tmOrange : Color.gray)
                    .cornerRadius(12)
                    .disabled(!canLogin || authManager.isLoading)
                    .padding(.top, 8)
                    
                    // Register Link
                    Button(action: { showingRegister = true }) {
                        HStack(spacing: 4) {
                            Text("Don't have an account?")
                                .foregroundColor(.gray)
                            Text("Sign up")
                                .foregroundColor(.tmOrange)
                                .fontWeight(.semibold)
                        }
                        .font(.subheadline)
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 32)
                
                Spacer()
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showingRegister) {
                RegisterView()
            }
        }
    }
    
    private var canLogin: Bool {
        !phoneNumber.trimmingCharacters(in: .whitespaces).isEmpty &&
        !password.trimmingCharacters(in: .whitespaces).isEmpty
    }
    
    private func login() {
        Task {
            _ = await authManager.login(
                phoneNumber: phoneNumber,
                password: password
            )
        }
    }
}

#Preview {
    LoginView()
        .environment(AuthenticationManager.shared)
}
