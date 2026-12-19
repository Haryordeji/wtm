//
//  SignUpView.swift
//  WhatsTheMove
//
//  One form: name, username, birthday (21+), phone and password. The server
//  checks everything again; this just catches mistakes early.
//

import SwiftUI

struct SignUpView: View {
    @Environment(Session.self) private var session

    @State private var firstName = ""
    @State private var lastName = ""
    @State private var handle = ""
    /// Not pre-filled: being 21 or over is something you state, not a default.
    @State private var birthDate: Date?
    @State private var showingBirthday = false
    /// Every problem at once, under the field it belongs to.
    @State private var problems: [Check: String] = [:]
    @State private var phone = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case first, last, handle, phone, password }
    private enum Check: Hashable { case name, handle, birthday, phone, password }

    var body: some View {
        Form {
            Section {
                TextField("First name", text: $firstName)
                    .textContentType(.givenName)
                    .focused($focus, equals: .first)
                    .submitLabel(.next)
                    .onSubmit { focus = .last }
                TextField("Last name", text: $lastName)
                    .textContentType(.familyName)
                    .focused($focus, equals: .last)
                    .submitLabel(.next)
                    .onSubmit { focus = .handle }
            } header: {
                Text("Name")
            } footer: {
                footer(.name, "Your friends see this.")
            }

            Section {
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(Color.wtmSecondary)
                    TextField("username", text: $handle)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .handle)
                        .submitLabel(.next)
                        .onSubmit { focus = .phone }
                }
            } header: {
                Text("Username")
            } footer: {
                footer(.handle, "How friends find you. Letters, numbers and underscores.")
            }

            Section {
                Button {
                    showingBirthday = true
                } label: {
                    LabeledContent("Birthday") {
                        Text(birthDate?.formatted(date: .long, time: .omitted) ?? "Add")
                            .foregroundStyle(birthDate == nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                    .contentShape(.rect)
                }
                .foregroundStyle(Color.primary)
            } footer: {
                footer(.birthday, "WTM is for people 21 and over. Your birthday is never shown to anyone.")
            }

            Section {
                TextField("Phone number", text: $phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .focused($focus, equals: .phone)
                SecureField("Password", text: $password)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(submit)
            } header: {
                Text("Sign in with")
            } footer: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if let problem = problems[.phone] { problemLabel(problem) }
                    footer(.password, "Use at least 8 characters for your password.")
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.wtmError)
                }
            }
        }
        .navigationTitle("Create account")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingBirthday) {
            BirthdaySheet(initial: birthDate) { birthDate = $0 }
        }
        .safeAreaInset(edge: .bottom) {
            ProgressButton(title: "Create account", isWorking: isWorking, action: submit)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .background(.bar)
        }
    }

    @ViewBuilder
    private func footer(_ check: Check, _ hint: String) -> some View {
        if let problem = problems[check] { problemLabel(problem) } else { Text(hint) }
    }

    private func problemLabel(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle")
            .foregroundStyle(Color.wtmError)
    }

    private func submit() {
        let first = firstName.trimmingCharacters(in: .whitespaces)
        let last = lastName.trimmingCharacters(in: .whitespaces)
        let name = handle.trimmingCharacters(in: .whitespaces).lowercased()
        let digits = phone.filter(\.isNumber)

        var found: [Check: String] = [:]
        if first.isEmpty || last.isEmpty { found[.name] = "Add your first and last name." }
        if name.range(of: "^[a-z0-9_]{3,30}$", options: .regularExpression) == nil {
            found[.handle] = "Usernames are 3 to 30 letters, numbers or underscores."
        }
        if let birthDate {
            let age = Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 0
            if age < 21 { found[.birthday] = "You need to be 21 or older to use WTM." }
        } else {
            found[.birthday] = "Add your birthday."
        }
        if digits.count < 10 { found[.phone] = "Enter your full phone number." }
        if password.count < 8 { found[.password] = "Use at least 8 characters for your password." }

        problems = found
        errorMessage = nil
        guard found.isEmpty, let birthDate else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await session.signUp(firstName: first, lastName: last, handle: name, phone: phone, password: password, birthDate: birthDate)
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}

/// A wheel you scroll on purpose, confirmed with Done.
private struct BirthdaySheet: View {
    @Environment(\.dismiss) private var dismiss
    let initial: Date?
    let onDone: (Date) -> Void
    @State private var value: Date

    init(initial: Date?, onDone: @escaping (Date) -> Void) {
        self.initial = initial
        self.onDone = onDone
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: calendar.component(.year, from: .now) - 25, month: 1, day: 1)) ?? .now
        _value = State(initialValue: initial ?? start)
    }

    var body: some View {
        NavigationStack {
            DatePicker("Birthday", selection: $value, in: Self.earliest...Date.now, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .navigationTitle("Birthday")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            onDone(value)
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium])
    }

    private static let earliest = Calendar.current.date(from: DateComponents(year: 1900, month: 1, day: 1)) ?? .distantPast
}

#Preview {
    NavigationStack { SignUpView() }
        .environment(Session())
}
