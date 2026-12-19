//
//  SignInView.swift
//  WhatsTheMove
//

import SwiftUI

struct SignInView: View {
    @Environment(Session.self) private var session

    @State private var phone = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case phone, password }

    var body: some View {
        Form {
            Section {
                TextField("Phone number", text: $phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .focused($focus, equals: .phone)
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(submit)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.wtmError)
                }
            }
        }
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focus = .phone }
        .safeAreaInset(edge: .bottom) {
            ProgressButton(title: "Sign in", isWorking: isWorking, action: submit)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .background(.bar)
        }
    }

    private func submit() {
        guard !phone.isEmpty, !password.isEmpty else {
            errorMessage = "Enter your phone number and password."
            return
        }
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await session.signIn(phone: phone, password: password)
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}

#Preview {
    NavigationStack { SignInView() }
        .environment(Session())
}
