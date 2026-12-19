---
name: ship-feature
description: End-to-end workflow to build and ship a WTM feature or significant change - understand context, research patterns, consult specialists, plan milestones, implement, test, get independent review, fix, and update docs and backlog. Use for any change beyond a small fix, especially work spanning backend and iOS or touching schema, API contracts or user flows.
argument-hint: "<feature or backlog item, e.g. B-08>"
---

# Ship: $ARGUMENTS

Take this from idea to verified and documented. Follow `.claude/rules/workflow.md` and `.claude/rules/engineering.md`, plus `.claude/rules/design.md` for UI.

## 1. Understand the feature and its context

- Find its backlog item, discovery brief (`docs/discovery/`) and acceptance criteria. If there aren't any acceptance criteria, write them now (testable, including privacy, empty and error states). If it's still unclear whether the feature is worth building, run the `product-discovery` skill first.
- Read the known issues for this area in `docs/CURRENT_STATE.md` and the relevant parts of `docs/ARCHITECTURE.md`.

## 2. Research existing patterns

- Find the closest existing implementation and follow it. For example, the close friends map shipped as schema, then endpoint, then iOS data layer, then UI (`docs/archive/WORKLOG.md`).
- Read every file you'll touch, and grep for callers of anything you'll change.
- For unfamiliar Apple or library APIs, read the official documentation first.

## 3. Consult specialists (in parallel, only those that apply)

- **software-architect**: schema or migration, API contract, jobs or caches, new dependency, or cross-cutting refactor.
- **ux-critic**: a new screen or a changed flow. Have it review the intended journey before you build it.
- **product-strategist**: only if scope or value is in doubt.

Brief each one with the goal, the constraints and the relevant files. Fold their findings into the plan, or note why you're not.

## 4. Plan

Write a short plan: milestones that each leave the app working, the files per milestone, the risks, and how each milestone gets verified. Typical order: migration, then endpoint plus curl checks, then iOS models and `APIClient`, then UI, then states and accessibility. If the plan hits the ask-first list in CLAUDE.md (destructive data changes, a runtime SDK or service that receives user data, or changing what WTM is), stop and get the user's OK. Otherwise proceed.

## 5. Implement

Work milestone by milestone. After each one, run that layer's checks (`npx tsc --noEmit`, the iOS target build) and fix failures before moving on. Keep changes minimal and in the codebase's existing style.

## 6. Test

- Exercise every acceptance criterion and record evidence: curl calls with expected status and body, including failure cases and other users' perspectives; simulator runs with screenshots of every changed state (light and dark, default and largest text, plus empty, loading and error).
- Add automated tests for pure logic where bugs would stay silent, if a test runner exists (see `docs/BACKLOG.md` B-11).

## 7. Independent review (in parallel)

- **qa-reviewer**: always. Give it the goal, acceptance criteria, changed files, and how to run the server and app. Don't give it your conclusions.
- **ux-critic**: any UI change. Give it the screenshots and the journey.
- **software-architect**: if schema, contracts, jobs or dependencies changed.

## 8. Fix

Fix every must-fix and blocker finding. For anything you decide not to fix, add a backlog item or a DECISIONS.md entry with the reason. Re-run the checks, and re-run the reviewer if the fixes were substantial.

## 9. Document and hand off

- `docs/CURRENT_STATE.md`: what now works, and any new known issue.
- `docs/ARCHITECTURE.md`: endpoint, schema or structure changes.
- `docs/BACKLOG.md`: close the item and add follow-ups.
- `docs/DECISIONS.md`: non-obvious calls.
- `docs/PROGRESS.md`: what shipped, verified vs not verified, what's next.
- Commit only per the git rules in `.claude/rules/workflow.md`.
- Tell the user in a few lines: what changed, how it was verified, what wasn't verified, and what's next. Then continue with the next backlog item unless the session was scoped to this one.
