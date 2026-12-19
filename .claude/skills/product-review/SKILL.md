---
name: product-review
description: Comprehensive WTM product quality review - overall experience, core user journeys, usability, visual consistency, feature quality, unnecessary complexity and differentiation - ending in a ranked list of the highest-impact improvements. Use at milestones, when reviving the project, before a TestFlight or launch push, or when asked how good the product is or what to fix first.
argument-hint: "[optional focus area]"
---

# Product review $ARGUMENTS

Produce a prioritized, evidence-backed list of what to improve. Generic feedback ("improve onboarding", "polish the UI") is a failure. Every recommendation names a screen or flow, the problem, the evidence and the fix. If a focus area was given, go deep on it but still check the core loop.

## 0. Prepare evidence

- Get the app running: local backend up with a seeded DB and test accounts (some with friends, close friends and presences), plus the iOS target build in the simulator. If that isn't possible, say so up front, review from code plus whatever screenshots you can capture, and lower your confidence everywhere.
- Capture screenshots of every state in the journeys below: light and dark, default and largest text. Save them under `/tmp/wtm-review/`.

## 1. Overall experience

From a fresh install: how long, and how many taps and fields, before a new user gets something of value? What does a returning user see on a Friday night? Is it obvious what WTM is for within 10 seconds?

## 2. Core journeys

Review each one end to end:
1. Sign up, complete the profile, and see the first recommendations.
2. "Where should we go tonight": For You, then bar detail, then a decision.
3. Add a friend (search and QR), accept, make them a close friend.
4. Turn location sharing on, see close friends, turn it off.
5. Edit profile and preferences; log out and back in.
6. Cold and degraded: a new user with no friends; location denied; nobody out anywhere.

## 3. Usability problems

Delegate each journey (or a group of them) to the **ux-critic** agent in parallel, with the screenshots and the relevant files.

## 4. Visual consistency

Across all screens: components, colors, type styles, spacing, icons, button styles and copy tone. List the inconsistencies, with the canonical version each should converge to (`.claude/rules/design.md`).

## 5. Feature quality

Does each feature reliably do its job? Have the **qa-reviewer** agent spot-check the riskiest flows: privacy boundaries, presence and location timing, and relationship states. Fold in the open issues from `docs/CURRENT_STATE.md`.

## 6. Unnecessary complexity

What could be removed or merged with no loss to the core loop? Look at screens, settings, profile fields, preference questions, score displays and legacy code paths. For each candidate, say what it costs to keep.

## 7. Differentiation

Ask the **product-strategist** agent: why would someone use WTM instead of a group chat, Snap Map or Find My, and is that reason visible in the product today? What would make it obvious?

## 8. Recommendations

Rank by impact (users affected x severity x closeness to the core loop) against effort (S/M/L). Give the top 5 to 10, each with:
- the problem and evidence (screenshot or `file:line`),
- the concrete change,
- the effort, plus who decides if it's a product call.

Then list "noticed, not worth it now" in one line each.

## Output

- Write the report to `docs/reviews/<YYYY-MM-DD>-product-review.md`.
- Add the top items to `docs/BACKLOG.md` at the right priority, propose ROADMAP.md changes, and add a PROGRESS.md entry.
- Reply to the user with the top 5 in one line each, plus the report path.
