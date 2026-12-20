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
    @Environment(\.dynamicTypeSize) private var typeSize
    let checkIn: CheckIn
    /// On a card of its own in the list; bare in the sheet, which is its card.
    var framed = true
    /// Where it's rated, so `npm run quality` can count check-ins by surface
    /// (B-51): the list's card, the map's sheet, or after a reminder tap.
    var surface = "tonight"
    let done: () -> Void

    @State private var rating: Rating?
    /// After rating, VoiceOver moves to the thanks, which says it's saved:
    /// an announcement would be cut off as the buttons go.
    @AccessibilityFocusState private var thanksFocused: Bool
    @State private var tags: Set<String> = []
    @State private var errorMessage: String?

    var body: some View {
        if framed {
            content.cardBackground()
        } else {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if rating == nil {
                // "Didn't go" beside the question, so it takes no row of its
                // own; under the buttons at accessibility sizes, and in the
                // sheet, where the top corner is a close button's place and
                // "Didn't go" can't be undone (UX twelfth pass).
                if didntGoBelow {
                    question
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        question
                        Spacer(minLength: 0)
                        didntGo
                    }
                }
                // Three across, the icon over the words, at equal widths;
                // stacked where they don't fit, and at accessibility sizes.
                if typeSize.isAccessibilitySize {
                    VStack(spacing: Space.s) { ratingButtons(across: false) }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.s) { ratingButtons(across: true) }
                        VStack(spacing: Space.s) { ratingButtons(across: false) }
                    }
                }
                if didntGoBelow { didntGo }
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
        // VoiceOver hears the ratings before "Didn't go", wherever it sits.
        .accessibilityElement(children: .contain)
        .sensoryFeedback(.success, trigger: rating)
    }

    private var question: some View {
        Text("How was \(checkIn.venue.name) \(checkIn.when)?")
            .font(.venueName(.headline))
            .accessibilityAddTraits(.isHeader)
            .accessibilitySortPriority(2)
    }

    private var didntGoBelow: Bool { typeSize.isAccessibilitySize || !framed }

    private var didntGo: some View {
        // Under the buttons it's a choice of its own, centered and tinted
        // like the app's other text buttons; beside the question, quieter.
        Button("Didn't go") { skip() }
            .font(didntGoBelow ? .subheadline.weight(.semibold) : .footnote)
            .foregroundStyle(didntGoBelow ? Color.wtmAccent : Color.wtmSecondary)
            .frame(maxWidth: didntGoBelow ? .infinity : nil, minHeight: 44)
            .contentShape(.rect)
            .accessibilityLabel("Didn't go to \(checkIn.venue.name)")
            .accessibilityInputLabels(["Didn't go"])
    }

    @ViewBuilder
    private func ratingButtons(across: Bool) -> some View {
        ForEach(Rating.allCases) { option in
            Button {
                rate(option)
            } label: {
                Group {
                    if across {
                        // Each as wide as the widest, so the row fits only
                        // where all three do at equal widths: measured by
                        // their sum, "Loved it" was cut short (QA eleventh pass).
                        // Bottoms aligned, so the words line up under icons
                        // of different heights (the heart is shorter).
                        ZStack(alignment: .bottom) {
                            ForEach(Rating.allCases) { stacked($0).hidden().accessibilityHidden(true) }
                            stacked(option)
                        }
                    } else {
                        Label(option.title, systemImage: option.symbol)
                    }
                }
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(SecondaryButtonStyle(fullWidth: true, tall: across))
            // Heard alone, "Loved it" doesn't say which place.
            .accessibilityHint("Rates \(checkIn.venue.name)")
            .accessibilitySortPriority(1)
        }
    }

    private func stacked(_ option: Rating) -> some View {
        VStack(spacing: Space.xs) {
            Image(systemName: option.symbol).imageScale(.large)
            Text(option.title)
        }
        .padding(.vertical, Space.s)
    }

    private func rate(_ value: Rating) {
        Task {
            do {
                try await APIClient.shared.send("PUT", "venues/\(checkIn.venue.id)/rating", body: ["value": value.rawValue, "surface": surface])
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
/// rated, to show what it was like. The sheet is the card's surface, so no
/// card sits on it.
struct CheckInSheet: View {
    let checkIn: CheckIn
    var surface = "map"
    let done: () -> Void
    @State private var height: CGFloat = 240

    var body: some View {
        ScrollView {
            CheckInCard(checkIn: checkIn, framed: false, surface: surface, done: done)
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.xl)
                .padding(.bottom, Space.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationBackground(Color.wtmCard)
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
