//
//  CollegePicker.swift
//  WhatsTheMove
//

import SwiftUI

let colleges: [String] = [
    "Princeton", "Harvard", "Yale", "Columbia", "MIT",
    "Stanford", "Penn", "Cornell", "Brown", "Dartmouth",
    "Duke", "Northwestern", "Vanderbilt", "Rice", "Notre Dame",
    "UC Berkeley", "UCLA", "USC", "NYU", "Boston University"
].sorted()

struct CollegePicker: View {
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var showCustomField = false
    @State private var customCollegeName = ""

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

                // Empty-state row when search returns nothing
                if filteredColleges.isEmpty && !searchText.isEmpty {
                    Text("No colleges match \"\(searchText)\"")
                        .foregroundColor(.gray)
                        .font(.subheadline)
                        .listRowBackground(Color.clear)
                }

                // "Other" row — always visible at the bottom
                Section {
                    if showCustomField {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Type your college name", text: $customCollegeName)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.words)
                            Button("Use this college") {
                                guard !customCollegeName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                                selection = customCollegeName.trimmingCharacters(in: .whitespaces)
                                dismiss()
                            }
                            .foregroundColor(.tmOrange)
                            .disabled(customCollegeName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    } else {
                        Button("Other (not listed)") {
                            showCustomField = true
                        }
                        .foregroundColor(.tmOrange)
                    }
                } header: {
                    Text("Not on the list?")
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
