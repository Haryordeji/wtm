---
paths:
  - "WhatsTheMove/**/*.swift"
---

# Design rules

The standard: WTM should feel like a polished, first-party-quality iOS app that a 22 to 30 year old would happily show friends. Design is part of every feature, not a pass at the end.

## Where the design is today (verified 2026-12-18)

- Brand color: `Color.tmOrange` (#F29940) and `Color.tmBackground` (cream), defined in `TheMoveApp.swift`. The tab bar is tinted orange. The asset catalog's AccentColor is empty.
- Mostly system text styles, plus a few hardcoded `.system(size:)` values. Spacing is mixed (4, 8, 10, 12, 16, 20, 24, 30, 40), and corner radii are 10, 12 and 16.
- No accessibility modifiers, haptics or localization. Hardcoded `Color.white` / `Color.gray` in places, so dark mode is unverified beyond the login screen.
- Orange against white is 2.2:1 contrast, which fails WCAG AA for text and for white text on orange buttons. Black on orange is 9.4:1.

## Native first

- Use SwiftUI system components, SF Symbols, system text styles, `NavigationStack`, sheets with detents, `.searchable`, `.refreshable` and `ContentUnavailableView` before building custom ones.
- Follow Apple's Human Interface Guidelines for navigation, sheets, alerts, permissions and gestures. If a custom control replaces a system one, it needs a reason.

## Information architecture and navigation

- Three tabs today: For You, Close Friends, Profile. Adding, removing or renaming a tab is a product decision.
- Each tab gets one `NavigationStack`. Use sheets for focused sub-tasks, and full-screen covers only for flows the user must finish.
- Every screen answers: where am I, what can I do here, what happens next.

## Typography, spacing, color

- Text uses system text styles (`.headline`, `.body`, `.subheadline`, `.caption`) so Dynamic Type works. Use fixed sizes only for decorative glyphs.
- Spacing comes from 4, 8, 12, 16, 24, 32 and 40. Use 16 for standard horizontal margins. Converge existing screens onto this set when you touch them.
- Surfaces and text use semantic colors (`.primary`, `.secondary`, `Color(.systemBackground)`, `Color(.secondarySystemBackground)`) so dark mode works. Orange is for the primary action and brand moments, not decoration.
- Orange can't carry text against white or cream. For text on orange, use a dark foreground or a darker brand shade that passes contrast.
- Define a new brand color once, in the asset catalog with light and dark variants.

## Components and consistency

- Reuse what exists (`BarCard`, `BadgedPinView`, `ScoreDots`, `Banner`, `LocationPinView`, the initials avatar) before making something new. The same concept looks the same everywhere: avatars, pills, primary and secondary buttons, list rows.
- One primary action per screen.

## Motion and feedback

- Animation shows cause and effect (selection, insertion, state change). Keep it short and use system springs. Respect Reduce Motion.
- Use `.sensoryFeedback` for meaningful moments (request accepted, favorite toggled, sharing turned on), not every tap.

## Accessibility (required, not polish)

- Every icon-only button and map pin gets an `.accessibilityLabel`. Combine elements that read as one thing.
- Color is never the only signal: the score tiers and the "out now" dot also need text or shape.
- Tap targets are at least 44x44 pt. Contrast is at least 4.5:1 for text and 3:1 for large text and UI parts.
- Layouts survive the largest accessibility text size. Key content scrolls rather than clipping (the login screen currently clips).

## States

Every screen that loads data designs all of its states:
- **Loading**: in place, without layout jumps.
- **Empty**: says why, plus one useful next action.
- **Error**: plain language and a retry, keeping stale data when that's better than blank.
- **Degraded**: no location permission, no friends out, profile incomplete, sharing off. `RecommendationView`'s banners are the pattern.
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
