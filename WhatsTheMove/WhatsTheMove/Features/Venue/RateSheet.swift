//
//  RateSheet.swift
//  WhatsTheMove
//
//  "Been": loved, liked or meh, plus optional chips about what it was like.
//  Also the report sheet for wrong data.
//

import SwiftUI

struct RateSheet: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let venue: Venue
    let current: Rating?
    /// The tags you gave last time, so rating again starts from them.
    let currentTags: [String]
    let onChange: (Rating?, [String]) -> Void

    @State private var rating: Rating?
    @State private var tags: Set<String>
    @State private var isWorking = false
    @State private var errorMessage: String?
    @ScaledMetric(relativeTo: .title3) private var iconWidth: CGFloat = 28

    init(venue: Venue, current: Rating?, currentTags: [String], onChange: @escaping (Rating?, [String]) -> Void) {
        self.venue = venue
        self.current = current
        self.currentTags = currentTags
        self.onChange = onChange
        // Set before the sheet shows, so starting from last time isn't a
        // selection (and its haptic).
        _rating = State(initialValue: current)
        _tags = State(initialValue: Set(currentTags))
    }

    private var unchanged: Bool { rating == current && tags == Set(currentTags) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    VStack(spacing: Space.s) {
                        ForEach(Rating.allCases) { option in
                            Button {
                                rating = option
                            } label: {
                                HStack(spacing: Space.m) {
                                    Image(systemName: option.symbol).font(.title3).frame(width: iconWidth)
                                    Text(option.title).font(.headline)
                                    Spacer()
                                    if rating == option { Image(systemName: "checkmark").font(.headline) }
                                }
                                .padding(.horizontal, Space.l)
                                .frame(minHeight: 56)
                                .foregroundStyle(rating == option ? Color.wtmOnFill : Color.primary)
                                .background(rating == option ? Color.wtmFill : Color.wtmCard, in: .rect(cornerRadius: Radius.control, style: .continuous))
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(rating == option ? .isSelected : [])
                        }
                    }
                    .sensoryFeedback(.selection, trigger: rating)

                    if rating != nil, let venueTags = session.meta?.venueTags {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Text("What was it like? (optional, up to 5)")
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            FlowLayout {
                                ForEach(venueTags) { tag in
                                    Chip(title: tag.label, isSelected: tags.contains(tag.key)) {
                                        if tags.contains(tag.key) { tags.remove(tag.key) } else if tags.count < 5 { tags.insert(tag.key) }
                                    }
                                    // At five, the rest wait until one is taken off.
                                    .disabled(tags.count >= 5 && !tags.contains(tag.key))
                                    .opacity(tags.count >= 5 && !tags.contains(tag.key) ? 0.5 : 1)
                                }
                            }
                        }
                    }

                    if current != nil {
                        Button("Remove my rating", role: .destructive) { remove() }
                            .font(.subheadline)
                            .foregroundStyle(Color.wtmError)
                            .frame(minHeight: 44)
                            .disabled(isWorking)
                    }

                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(Color.wtmError)
                    }
                }
                .padding(Space.l)
            }
            .background(Color.wtmPage)
            .navigationTitle(venue.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(rating == nil || isWorking || unchanged)
                }
            }
        }
        // Full height when there's a rating to change, so your tags and
        // "Remove my rating" are in view, and when large text needs the room.
        .presentationDetents(current != nil || typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private func save() {
        guard let rating else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await APIClient.shared.send("PUT", "venues/\(venue.id)/rating", body: ["value": rating.rawValue, "surface": "venue"])
                // Unchanged tags aren't sent; cleared ones are, so they go.
                if tags != Set(currentTags) {
                    try await APIClient.shared.send("PUT", "venues/\(venue.id)/tags", body: ["tags": Array(tags)])
                }
                CheckInReminder.cancel(venueId: venue.id)
                onChange(rating, tags.sorted())
                dismiss()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }

    private func remove() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await APIClient.shared.send("DELETE", "venues/\(venue.id)/rating")
                onChange(nil, [])
                dismiss()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}

struct ReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let venue: Venue

    @State private var kind: ReportKind = .wrongHours
    @State private var note = ""
    @State private var isWorking = false
    @State private var sent = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label("Thanks. We'll check it.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.tint)
                    }
                } else {
                    Section("What's wrong?") {
                        Picker("Problem", selection: $kind) {
                            ForEach(ReportKind.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section {
                        TextField("Details, like the right hours (optional)", text: $note, axis: .vertical)
                            .lineLimit(3...6)
                    }
                    if let errorMessage {
                        Section { Text(errorMessage).foregroundStyle(Color.wtmError) }
                    }
                }
            }
            .navigationTitle("Report a problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? "Done" : "Cancel") { dismiss() }
                }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send") { send() }.disabled(isWorking)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func send() {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await APIClient.shared.send("POST", "venues/\(venue.id)/reports", body: ["kind": kind.rawValue, "note": note.isEmpty ? nil : note])
                withAnimation { sent = true }
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }
}
