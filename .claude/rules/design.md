---
paths:
  - "WhatsTheMove/**/*.swift"
---

# Design rules

The standard: WTM should feel like a polished, first-party-quality iOS app that a 22 to 30 year old would happily show friends. Design is part of every feature, not a pass at the end.

## Where the design is today (verified 2026-12-19)

- Everything visual is defined in code in `Design/Theme.swift` (D-024): colors with light and dark values, spacing (`Space`: 4, 8, 12, 16, 24, 32) and radii (`Radius.card` 16, `Radius.control` 14).
- Brand orange #F29940 (`wtmFill`) fills the one primary button and selected chips, with near-black text on it (`wtmOnFill`, 8.4:1). Orange text and icons use `wtmAccent`: #A9530A in light mode (5.4:1 on white) and the brand orange in dark mode. Hours use `wtmOpen`, `wtmSoon` and `wtmClosed`, errors use `wtmError`; all pass 4.5:1 in both modes. Pages use grouped backgrounds (`wtmPage`, `wtmCard`).
- Venue names are set in the serif system font (`.venueName(...)`) so places read apart from UI text. Everything else uses system text styles.
- Checked in the simulator on 2026-12-19: Tonight, venue, Friends, group vote, sign-up and onboarding, in light and dark and at the largest accessibility size.

## Native first

- Use SwiftUI system components, SF Symbols, system text styles, `NavigationStack`, sheets with detents, `.searchable`, `.refreshable` and `ContentUnavailableView` before building custom ones.
- Follow Apple's Human Interface Guidelines for navigation, sheets, alerts, permissions and gestures. If a custom control replaces a system one, it needs a reason.

## Information architecture and navigation

- Three tabs (D-010): Tonight ("where should I go?"), Friends ("what's my circle doing?"), You (your places, taste and settings). Adding, removing or renaming a tab is a product decision.
- Each tab gets one `NavigationStack`. Use sheets for focused sub-tasks, and full-screen covers only for flows the user must finish.
- Every screen answers: where am I, what can I do here, what happens next.

## Typography, spacing, color

- Text uses system text styles (`.headline`, `.body`, `.subheadline`, `.caption`) so Dynamic Type works. Use fixed sizes only for decorative glyphs.
- Spacing comes from 4, 8, 12, 16, 24, 32 and 40. Use 16 for standard horizontal margins. Converge existing screens onto this set when you touch them.
- Surfaces and text use semantic colors (`.primary`, `.secondary`, `Color(.systemBackground)`, `Color(.secondarySystemBackground)`) so dark mode works. Orange is for the primary action and brand moments, not decoration.
- Orange can't carry text against white or cream. For text on orange, use a dark foreground or a darker brand shade that passes contrast.
- Define a new color once, in `Design/Theme.swift`, with light and dark values that pass contrast (not the asset catalog: D-024).

## Components and consistency

- Reuse what exists before making something new: `PickCard`, `ReasonRow`, `HoursText`, `Chip`, `Avatar` and `AvatarStack`, `NoticeBar`, `LoadingView` and `ErrorStateView` (`Design/Components.swift`). The same concept looks the same everywhere.
- Buttons have three roles. `.primary` is the one main action on a screen, full width. `.primaryCompact` is a row's own commit action ("Add", "Accept", "You're in"). `.secondary` and `.secondaryWide` are everything else: gray fill and normal text color. Don't tint system bordered buttons with the accent; that fails contrast.
- Capsules mean "you can tap this" (chips, buttons). Information is plain text, not pills.
- One primary action per screen.

## Motion and feedback

- Animation shows cause and effect (selection, insertion, state change). Keep it short and use system springs. Respect Reduce Motion.
- Use `.sensoryFeedback` for meaningful moments (request accepted, saved, joined a plan, a rating), not every tap.

## Accessibility (required, not polish)

- Every icon-only button and map pin gets an `.accessibilityLabel`. Combine elements that read as one thing.
- Read what VoiceOver gets on every screen you change with `-wtmAXDump YES` (CLAUDE.md): each control makes sense heard alone (a lone "Save" in a list doesn't), titles are headings, fields have labels, and nothing reads twice.
- Color is never the only signal: hours states pair an icon with words, selected chips carry the selected trait, and map pins are numbered.
- Tap targets are at least 44x44 pt. Contrast is at least 4.5:1 for text and 3:1 for large text and UI parts.
- Layouts survive the largest accessibility text size. Key content scrolls rather than clipping (the login screen currently clips).

## States

Every screen that loads data designs all of its states:
- **Loading**: in place, without layout jumps.
- **Empty**: says why, plus one useful next action.
- **Error**: plain language and a retry, keeping stale data when that's better than blank.
- **Degraded**: location off, approximate or stale, outside NYC, no friends yet, a new account with no taste yet. Tonight's `NoticeBar`s and the "Make these picks yours" card are the pattern.
- **Permission flows**: explain the value before the system prompt. Ask for When In Use in context, and Always only when a feature needs it.

## Copy

Short, specific and human, in sentence case. Say what happened and what to do. No filler ("Oops!", "Welcome back!"), no exclamation marks as decoration, no jargon like "presence" or "affinity" in the UI.

## Avoid generic AI-made UI

No uniform rounded cards with drop shadows everywhere, cards inside cards, gradient fills, emoji as icons, pills and badges stacked on every row, everything centered or bold, or decorative numbers that mean nothing to users (ask whether a score breakdown is useful or noise).

## Critique before shipping

For any UI change:
1. Build, run in the simulator, and screenshot every changed state: light and dark, default and largest text, plus empty, loading and error.
2. Walk the whole journey, from entry point to task to exit, not just the screen you changed.
3. Have the ux-critic agent review the screenshots and the flow. Fix everything rated "must fix" before calling it done.
