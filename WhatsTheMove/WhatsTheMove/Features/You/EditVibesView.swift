//
//  EditVibesView.swift
//  WhatsTheMove
//

import SwiftUI

struct EditVibesView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("These shape your picks along with the places you rate.")
                    .foregroundStyle(Color.wtmSecondary)
                if let vibes = session.meta?.vibes {
                    FlowLayout {
                        ForEach(vibes) { vibe in
                            Chip(title: vibe.label, isSelected: selected.contains(vibe.key)) {
                                if selected.contains(vibe.key) { selected.remove(vibe.key) } else { selected.insert(vibe.key) }
                            }
                        }
                    }
                    .sensoryFeedback(.selection, trigger: selected)
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(Color.wtmError)
                }
            }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Your kind of night")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(selected.isEmpty || isWorking || selected == Set(session.me?.vibes ?? []))
            }
        }
        .onAppear { selected = Set(session.me?.vibes ?? []) }
    }

    private func save() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await session.update(["vibes": Array(selected)])
                session.noteListChange()
                dismiss()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}
