//
//  CheckInCard.swift
//  WhatsTheMove
//
//  The day after a plan: "How was it?" One tap rates it; a few optional chips
//  say what it was like. This is how WTM learns taste and builds venue facts
//  that no map has (talkable, cover, line).
//

import SwiftUI

struct CheckInCard: View {
    @Environment(Session.self) private var session
    let checkIn: CheckIn
    let done: () -> Void

    @State private var rating: Rating?
    /// After rating, VoiceOver moves to the thanks, which says it's saved:
    /// an announcement would be cut off as the buttons go.
    @AccessibilityFocusState private var thanksFocused: Bool
    @State private var tags: Set<String> = []
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if rating == nil {
                Text("How was \(checkIn.venue.name)?")
                    .font(.venueName(.headline))
                    .accessibilityAddTraits(.isHeader)
                // Three across, the icon over the words: side by side, equal
                // widths cut "Loved it" short. Stacked when even that won't fit.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s) { ratingButtons(across: true) }
                    VStack(spacing: Space.s) { ratingButtons(across: false) }
                }
                Button("Didn't go") { skip() }
                    .font(.footnote)
                    .foregroundStyle(Color.wtmSecondary)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            } else if let venueTags = session.meta?.venueTags {
                Text("Thanks. What was it like? (up to 5)")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($thanksFocused)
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
                Button(tags.isEmpty ? "Skip" : "Done") { finish() }
                    .buttonStyle(.secondary)
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(Color.wtmError)
            }
        }
        .cardBackground()
        .sensoryFeedback(.success, trigger: rating)
    }

    @ViewBuilder
    private func ratingButtons(across: Bool) -> some View {
        ForEach(Rating.allCases) { option in
            Button {
                rate(option)
            } label: {
                Group {
                    if across {
                        VStack(spacing: Space.xs) {
                            Image(systemName: option.symbol).imageScale(.large)
                            Text(option.title)
                        }
                        .padding(.vertical, Space.s)
                    } else {
                        Label(option.title, systemImage: option.symbol)
                    }
                }
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.secondaryWide)
            // Heard alone, "Loved it" doesn't say which place.
            .accessibilityHint("Rates \(checkIn.venue.name)")
        }
    }

    private func rate(_ value: Rating) {
        Task {
            do {
                try await APIClient.shared.send("PUT", "venues/\(checkIn.venue.id)/rating", body: ["value": value.rawValue, "surface": "lists"])
                rating = value
                // Once the thanks is on screen: VoiceOver can't move to it before.
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    thanksFocused = true
                }
                CheckInReminder.cancel(venueId: checkIn.venue.id)
                session.noteChange()
            } catch {
                errorMessage = APIError.from(error).message
            }
        }
    }

    private func skip() {
        SkippedCheckIns.add(checkIn)
        CheckInReminder.cancel(venueId: checkIn.venue.id)
        done()
    }

    private func finish() {
        guard !tags.isEmpty else { return done() }
        Task {
            do {
                try await APIClient.shared.send("PUT", "venues/\(checkIn.venue.id)/tags", body: ["tags": Array(tags)])
                done()
            } catch {
                // The rating went through; say the tags didn't, and keep them
                // picked so Done tries again.
                errorMessage = "Couldn't save those tags. \(APIError.from(error).message)"
            }
        }
    }
}

/// The card in a sheet, from the map: as tall as the card, which grows once
/// rated, to show what it was like.
struct CheckInSheet: View {
    let checkIn: CheckIn
    let done: () -> Void
    @State private var height: CGFloat = 240

    var body: some View {
        ScrollView {
            CheckInCard(checkIn: checkIn, done: done)
                .padding(.horizontal, Space.l)
                .padding(.top, Space.xl)
                .padding(.bottom, Space.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.wtmPage)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }
}

/// Check-ins the user said they didn't go to. Kept on the phone only.
enum SkippedCheckIns {
    private static let key = "checkins.skipped"

    static func contains(_ checkIn: CheckIn) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(id(checkIn))
    }

    static func add(_ checkIn: CheckIn) {
        let list = (UserDefaults.standard.stringArray(forKey: key) ?? []) + [id(checkIn)]
        UserDefaults.standard.set(Array(list.suffix(50)), forKey: key)
    }

    private static func id(_ checkIn: CheckIn) -> String {
        "\(checkIn.venue.id)|\(Int(checkIn.night.timeIntervalSince1970))"
    }
}
