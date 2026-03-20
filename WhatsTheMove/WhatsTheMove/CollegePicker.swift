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
