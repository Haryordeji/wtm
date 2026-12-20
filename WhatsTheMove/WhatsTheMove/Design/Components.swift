//
//  Components.swift
//  WhatsTheMove
//
//  The small pieces every screen shares: buttons, chips, avatars, reasons,
//  hours, and the loading / empty / error states.
//

import SwiftUI

// MARK: - Buttons

/// The one primary action on a screen: brand fill, dark text. The compact
/// form is for a row's own action ("Add", "Accept"): same colors, a capsule.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .headline)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : 50)
            .padding(.horizontal, Space.l)
            .foregroundStyle(isEnabled ? Color.wtmOnFill : Color.secondary)
            .background(isEnabled ? Color.wtmFill : Color(.tertiarySystemFill), in: compact ? AnyShape(.capsule) : AnyShape(.rect(cornerRadius: Radius.control, style: .continuous)))
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static var primaryCompact: PrimaryButtonStyle { PrimaryButtonStyle(compact: true) }
}

/// Secondary actions ("I'm in", "Vote for this"): gray fill and the normal text
/// color, which passes contrast everywhere and keeps orange for the one
/// primary action on a screen.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var fullWidth = false
    /// Taller than a line (an icon over the words): a capsule that tall reads
    /// as a blob, so the corners of the primary button.
    var tall = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = tall ? AnyShape(.rect(cornerRadius: Radius.control, style: .continuous)) : AnyShape(.capsule)
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, tall ? Space.s : Space.l)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background(Color(.secondarySystemFill), in: shape)
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static var secondaryWide: SecondaryButtonStyle { SecondaryButtonStyle(fullWidth: true) }
}

/// A primary button that shows progress while its action runs.
struct ProgressButton: View {
    let title: String
    var isWorking: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(isWorking ? 0 : 1)
                if isWorking { ProgressView().tint(Color.wtmOnFill) }
            }
        }
        .buttonStyle(.primary)
        .disabled(isWorking)
        .accessibilityLabel(isWorking ? "\(title), working" : title)
    }
}

// MARK: - Chips

struct Chip: View {
    let title: String
    var systemImage: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                if let systemImage { Image(systemName: systemImage).imageScale(.small) }
                Text(title)
            }
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .padding(.horizontal, Space.m)
            .frame(minHeight: 36)
            .foregroundStyle(isSelected ? Color.wtmOnFill : Color.primary)
            .background(isSelected ? Color.wtmFill : Color(.tertiarySystemFill), in: .capsule)
            .padding(.vertical, Space.xs) // 44 pt tap target around the 36 pt capsule
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Lays out chips in rows that wrap.
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews: subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                let y = rows[rows.count - 1].y + rows[rows.count - 1].height + spacing
                rows.append(Row(y: y))
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

// MARK: - People

struct Avatar: View {
    let name: String
    var size: CGFloat = 32

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Self.color(for: name), in: .circle)
            .accessibilityHidden(true)
    }

    /// A stable, muted color per name, dark enough for white text.
    static func color(for name: String) -> Color {
        let hash = name.unicodeScalars.reduce(UInt32(5381)) { ($0 &<< 5) &+ $0 &+ $1.value }
        let hue = Double(hash % 360) / 360
        return Color(hue: hue, saturation: 0.45, brightness: 0.45) // white initial stays above 4.5:1 for every hue
    }
}

struct AvatarStack: View {
    let names: [String]
    var size: CGFloat = 24
    var limit = 3

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(names.prefix(limit).enumerated()), id: \.offset) { _, name in
                Avatar(name: name, size: size)
                    .overlay(Circle().stroke(Color.wtmCard, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Venue bits

struct ReasonRow: View {
    let reason: Reason
    /// Fewer words than the reason's own, where a line can't hold them (a
    /// map card's).
    var text: String? = nil

    var body: some View {
        Label {
            Text(text ?? reason.text)
                .font(.subheadline)
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: reason.symbol)
                .font(.footnote)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
        }
        .labelStyle(ReasonLabelStyle())
    }
}

private struct ReasonLabelStyle: LabelStyle {
    // Grows with Dynamic Type so large icons never overlap the text.
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            configuration.icon.frame(width: iconWidth)
            configuration.title
        }
    }
}

struct HoursText: View {
    let hours: HoursStatus

    var body: some View {
        if !hours.text.isEmpty {
            HStack(spacing: Space.xs) {
                Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
                Text(hours.text)
            }
            .font(.subheadline)
            .foregroundStyle(color)
        }
    }

    private var symbol: String {
        switch hours.state {
        case .open: return "clock"
        case .closingSoon: return "clock.badge.exclamationmark"
        case .opensLater: return "clock.arrow.circlepath"
        case .closed: return "moon.zzz"
        case .unknown: return "questionmark.circle"
        }
    }

    private var color: Color {
        switch hours.state {
        case .open: return .wtmOpen
        case .closingSoon: return .wtmSoon
        case .closed: return .wtmClosed
        case .opensLater, .unknown: return .wtmSecondary
        }
    }
}

// MARK: - States

struct LoadingView: View {
    var label = "Loading"

    var body: some View {
        ProgressView()
            .controlSize(.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(label)
    }
}

struct ErrorStateView: View {
    let error: APIError
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(error.code == "OFFLINE" ? "You're offline" : "Couldn't load this", systemImage: error.code == "OFFLINE" ? "wifi.slash" : "exclamationmark.triangle")
        } description: {
            Text(error.message)
        } actions: {
            Button("Try again") { Task { await retry() } }
                .buttonStyle(.secondary)
        }
    }
}

/// A slim notice above content: degraded states like location off.
struct NoticeBar: View {
    let systemImage: String
    let text: String
    /// The place it's about: named in semibold, and the text reads as
    /// yours (your plan, your check-in), not as a notice.
    var place: String?
    /// For one row, where the text would be cut short.
    var shortText: String?
    /// Over a map, where even the short text needs more than two lines: this
    /// instead of the place's name alone (the check-in's question, which the
    /// name alone dropped: UX sixteenth pass).
    var fallback: String?
    /// Tapping the text opens what it's about (the plan's place), as the
    /// list's banner does; the hint says what happens. Before the other
    /// optional parameters, so a trailing closure is always `action`: after
    /// them, Swift 6 would hand it to this one and every bar's button would
    /// do nothing (QA fourteenth pass).
    var textAction: (() -> Void)?
    var textHint: String?
    /// The text does what the action does (the check-in's question opens
    /// the rating): VoiceOver and Voice Control get one button, the action,
    /// which answers to the place's name too (UX fifteenth pass).
    var textRepeatsAction = false
    var actionTitle: String?
    /// What VoiceOver hears for the action, where its title alone doesn't
    /// say what it acts on ("Rate", "Directions"). Voice Control still
    /// answers to the title.
    var actionLabel: String?
    /// Over a map from the largest standard size up, the action as this
    /// symbol, so the place's name has the row: titled, it cut 6 names at
    /// xxxLarge on an iPhone SE (measured with the system font).
    var actionImage: String?
    /// Floating on its own (Undo): readable text, not fine print.
    var prominent = false
    /// Over a map: one row where it fits, the short text where the whole
    /// doesn't, and never more than two lines: the fallback or the place's
    /// name alone, and cut at the end as a last resort (cut in the middle,
    /// names read as fragments: UX sixteenth pass). Wrapping to three or four lines
    /// left an iPhone SE at accessibility sizes a map 10 to 40 points tall
    /// (UX fifteenth pass). VoiceOver hears the whole text.
    var oneRow = false
    var action: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Over a map, centered: on the first line's baseline, wrapped text's
        // button started below the action's, and the strip above it took no
        // tap (QA fifteenth pass).
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            // The gap before the action inside the text's button, so it takes
            // the tap too (QA sixteenth pass).
            : AnyLayout(HStackLayout(alignment: oneRow ? .center : .firstTextBaseline, spacing: textAction == nil ? Space.s : 0))
        layout {
            if let textAction {
                // As tall as the bar, so the row beside the action takes the
                // tap, not just the line of text (UX fourteenth pass).
                // The bar's leading margin inside the button, so a tap there
                // isn't lost (UX fifteenth pass).
                Button(action: textAction) { content.frame(minHeight: oneRow && actionTitle != nil ? 44 : nil).padding(.leading, Space.l).padding(.trailing, actionTitle == nil ? 0 : Space.s).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(text)
                    .accessibilityHint(textRepeatsAction ? "" : textHint ?? "")
                    .accessibilityRemoveTraits(textRepeatsAction ? .isButton : [])
                    .accessibilityAddTraits(textRepeatsAction ? .isStaticText : [])
                    // Voice Control answers to the place's name too, on the
                    // action where the two do the same.
                    .accessibilityInputLabels(textRepeatsAction ? [text] : place.map { [$0, text] } ?? [text])
            } else {
                content.padding(.leading, Space.l)
            }
            if let actionTitle, let action {
                let symbol = oneRow && typeSize >= .xxxLarge ? actionImage : nil
                Button(action: action) {
                    if let symbol { Image(systemName: symbol) } else { Text(actionTitle) }
                }
                .font((prominent ? Font.subheadline : .footnote).weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .padding(.leading, stacked ? Space.l : 0)
                .accessibilityLabel(actionLabel ?? actionTitle)
                .accessibilityInputLabels([actionTitle] + (textRepeatsAction ? place.map { [$0] } ?? [] : []))
                // A symbol alone: held, the title shows large.
                .accessibilityShowsLargeContentViewer {
                    Label { Text(actionTitle) } icon: { if let symbol { Image(systemName: symbol) } }
                }
            }
        }
        .padding(.trailing, Space.l)
        // In one row the action's 44 points are the bar's height, so a bar
        // over the map takes no more of it than it must.
        .padding(.vertical, oneRow && actionTitle != nil ? 0 : Space.m)
        .background(Color.wtmCard, in: .rect(cornerRadius: Radius.control, style: .continuous))
    }

    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: systemImage).foregroundStyle(Color.wtmSecondary).accessibilityHidden(true)
            Group {
                if oneRow {
                    ViewThatFits(in: .horizontal) {
                        message(text).lineLimit(1)
                        if let shortText { message(shortText).lineLimit(1) }
                        // Two lines at most, in full where they hold it (QA
                        // thirteenth and fourteenth passes: "Your plan:
                        // Brooklyn Ice..." cut short), shortest last.
                        AtMost(height: lineHeight * 2.5) {
                            ViewThatFits(in: .vertical) {
                                if let shortText { message(shortText).fixedSize(horizontal: false, vertical: true) }
                                if let last = fallback ?? place { message(last).fixedSize(horizontal: false, vertical: true) }
                                message(fallback ?? place ?? shortText ?? text).lineLimit(2).truncationMode(.tail)
                            }
                        }
                    }
                    // Wrapped text off the bar's edges; one line stays 44.
                    .padding(.vertical, Space.xs)
                    // The short form is all VoiceOver would hear.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text)
                    .accessibilityAddTraits(.isStaticText)
                } else {
                    message(text).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(prominent ? .subheadline : .footnote)
            .foregroundStyle(prominent || place != nil ? Color.primary : Color.wtmSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// At accessibility sizes the action goes under the text, so neither is
    /// squeezed into breaking words; over a map it stays beside it.
    private var stacked: Bool { typeSize.isAccessibilitySize && !oneRow }

    /// One line of the bar's text at the size it's shown (capped where the
    /// bar is), for the two-line limit.
    private var lineHeight: CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        return UIFont.preferredFont(forTextStyle: prominent ? .subheadline : .footnote, compatibleWith: traits).lineHeight
    }

    /// The text, with the place's name set apart: its last mention, where
    /// the texts put it, so a friend who shares its name stays plain.
    private func message(_ text: String) -> Text {
        guard let place, let range = text.range(of: place, options: .backwards) else { return Text(text) }
        return Text(text[..<range.lowerBound]) + Text(place).fontWeight(.semibold) + Text(text[range.upperBound...])
    }
}

/// Offers its one view the width it's offered and at most `height`, so a
/// `ViewThatFits(in: .vertical)` inside takes the first form that wraps
/// within it.
private struct AtMost: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: height))
    }
}

// MARK: - Helpers

extension View {
    /// A content block on the grouped page background.
    func cardBackground(_ color: Color = .wtmCard) -> some View {
        padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }
}
