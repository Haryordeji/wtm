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
    /// On the map: the pin's number, so card and pin read as one.
    var rank: Int?
    /// On the map: as tall as the row's tallest card, so there's no gap above
    /// a shorter one where a tap reaches neither the card nor the map.
    var fillsHeight = false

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
                    .padding(.trailing, 44) // room for the save button
                metaLine
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                HoursText(hours: pick.hours)
            }

            if !pick.reasons.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(Array(pick.reasons.prefix(reasonLimit).enumerated()), id: \.offset) { index, reason in
                        HStack(spacing: Space.s) {
                            ReasonRow(reason: reason)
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
        .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        .cardBackground()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var firstFriendReason: Int? {
        pick.reasons.prefix(reasonLimit).firstIndex { $0.kind.hasPrefix("friends_") }
    }

    /// "Wine bar · East Village · 6 min walk". The walk, the deciding fact at
    /// 11pm, is full strength.
    private var metaLine: Text {
        let place = pick.venue.kindAndPlace
        let base = Text(place).foregroundStyle(Color.wtmSecondary)
        guard showsWalk, let walk = Format.howFar(walk: pick.walkMinutes, meters: pick.distanceMeters) else { return base }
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

/// Bookmark toggle for "want to go". 44 pt target.
struct SaveButton: View {
    let isSaved: Bool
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
        .accessibilityLabel(isSaved ? "Saved" : "Save")
        .accessibilityHint(isSaved ? "Removes it from your want-to-go list" : "Adds it to your want-to-go list")
        .sensoryFeedback(.impact(weight: .light), trigger: isSaved)
    }
}
