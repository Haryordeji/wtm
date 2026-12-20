//
//  PickCard.swift
//  WhatsTheMove
//
//  One pick: the place, how far, whether it's open, and why it's here. The top
//  pick gets the most room; picks further down get shorter, so the list reads
//  as a ranking rather than a directory.
//

import SwiftUI

struct PickCard: View {
    enum Style { case top, standard, compact }

    @Environment(\.dynamicTypeSize) private var typeSize
    let pick: Pick
    var style: Style = .standard
    /// Walk times only mean something from where you are, not from an area's center.
    var showsWalk = true
    /// On the map: the pin's number, so card and pin read as one. Map cards
    /// keep each fact to one line and take the row's height, so they come out
    /// nearly the same size, with no gap above a shorter one where a tap
    /// reaches neither the card nor the map. From xxxLarge up the name and a
    /// lone reason keep to one line too: the row takes its tallest card's
    /// height, and one card's two-line name and reason left an iPhone SE's
    /// map 45 points tall (QA seventeenth pass), the other cards padded (UX
    /// seventeenth pass). A reason that doesn't fit its line says its point
    /// in fewer words (`shorter`). VoiceOver hears the whole text.
    var rank: Int?

    private var onMap: Bool { rank != nil }

    private var reasonLimit: Int {
        switch style {
        case .top: return 3
        case .standard: return 2
        case .compact: return 1
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: style == .compact ? Space.s : Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(rank.map { "\($0) · \(pick.venue.name)" } ?? pick.venue.name)
                    .font(.venueName(style == .top ? .title2 : style == .compact ? .headline : .title3))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(onMap ? 1 : nil)
                    .padding(.trailing, onMap ? 0 : 44) // room for the save button
                Group {
                    if onMap {
                        // One line that keeps the walk: the neighborhood goes
                        // first, since the map shows where it is, then the kind
                        // ("Pub · 14 min walk" where the neighborhood is long).
                        let venue = pick.venue
                        let kind = venue.category == "bar" ? nil : venue.categoryLabel
                        let place = venue.neighborhood ?? venue.kindAndPlace
                        ViewThatFits(in: .horizontal) {
                            metaLine(venue.kindAndPlace)
                            if let kind { metaLine(kind) }
                            metaLine(place)
                            metaLine(walk == nil ? place : "")
                        }
                        // The line that fits is all VoiceOver would hear.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([venue.kindAndPlace, walk].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    } else {
                        metaLine(pick.venue.kindAndPlace)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.subheadline)
                HoursText(hours: pick.hours)
            }

            if !pick.reasons.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(Array(pick.reasons.prefix(reasonLimit).enumerated()), id: \.offset) { index, reason in
                        HStack(spacing: Space.s) {
                            if onMap, mapReasonLines == 1 {
                                // Cut at the end, a taste reason lost its point:
                                // "Matches your taste for…" on 33 of 69 cards
                                // at AX1 (UX eighteenth pass).
                                ViewThatFits(in: .horizontal) {
                                    ForEach(reason.onMap, id: \.self) { ReasonRow(reason: reason, text: $0).lineLimit(1) }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(reason.text)
                            } else if onMap {
                                ReasonRow(reason: reason, text: reason.onMap[0])
                                    .lineLimit(mapReasonLines)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(reason.text)
                            } else {
                                ReasonRow(reason: reason)
                            }
                            // The faces of the people this reason names. At
                            // accessibility sizes the names in the text are enough.
                            if index == firstFriendReason, !typeSize.isAccessibilitySize {
                                let people = pick.social.named(by: reason)
                                if !people.isEmpty { AvatarStack(names: people.map(\.firstName), size: 20) }
                            }
                        }
                    }
                }
            }
        }
        .lineLimit(onMap ? 1 : nil)
        .frame(maxHeight: onMap ? .infinity : nil, alignment: .top)
        .cardBackground()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// On the map a lone reason may take two lines, except from xxxLarge up
    /// (`rank`).
    private var mapReasonLines: Int {
        pick.reasons.prefix(reasonLimit).count == 1 && typeSize < .xxxLarge ? 2 : 1
    }

    private var firstFriendReason: Int? {
        pick.reasons.prefix(reasonLimit).firstIndex { $0.kind.hasPrefix("friends_") }
    }

    private var walk: String? {
        showsWalk ? Format.howFar(walk: pick.walkMinutes, meters: pick.distanceMeters) : nil
    }

    /// "Wine bar · East Village · 6 min walk". The walk, the deciding fact at
    /// 11pm, is full strength.
    private func metaLine(_ place: String) -> Text {
        let base = Text(place).foregroundStyle(Color.wtmSecondary)
        guard let walk else { return base }
        let walkText = Text(walk).foregroundStyle(.primary)
        return place.isEmpty ? walkText : base + Text(" · ").foregroundStyle(Color.wtmSecondary) + walkText
    }

    /// Shown while the first picks load, without layout jumps.
    static var placeholder: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("A good bar nearby").font(.venueName(.title3))
                Text("Neighborhood · 5 min walk").font(.subheadline)
                Text("Open till 2am").font(.subheadline)
            }
            VStack(alignment: .leading, spacing: Space.s) {
                Text("A reason it fits you").font(.subheadline)
                Text("Another reason it fits").font(.subheadline)
            }
        }
        .cardBackground()
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

private extension Reason {
    /// Its words on a map card, then fewer for a line that can't hold them.
    /// A taste reason's point is the vibes it names, said one way on every
    /// card ("Your taste: dive bars and pubs", then "Your taste: dive bars",
    /// then "Taste: dive bars"): the strip read "Matches your taste for
    /// cocktails" on one card and "Your taste: cocktails and live music" a
    /// swipe away, and "Your taste: outdoor dri…" on an iPhone SE at AX1
    /// (UX nineteenth pass). The list and the place's page keep the
    /// sentence, and VoiceOver hears it everywhere.
    var onMap: [String] {
        let prefix = "Matches your taste for "
        guard kind == "taste", text.hasPrefix(prefix) else { return [text] }
        let vibes = String(text.dropFirst(prefix.count))
        let first = vibes.components(separatedBy: " and ").first ?? vibes
        return ["Your taste: \(vibes)"] + (first == vibes ? [] : ["Your taste: \(first)"]) + ["Taste: \(first)"]
    }
}

/// Bookmark toggle for "want to go". 44 pt target.
struct SaveButton: View {
    let isSaved: Bool
    /// Heard and spoken with the button, so it makes sense alone in a list.
    var placeName: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(isSaved ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(placeName.map { isSaved ? "Saved, \($0)" : "Save \($0)" } ?? (isSaved ? "Saved" : "Save"))
        .accessibilityHint(isSaved ? "Removes it from your want-to-go list" : "Adds it to your want-to-go list")
        .sensoryFeedback(.impact(weight: .light), trigger: isSaved)
    }
}
