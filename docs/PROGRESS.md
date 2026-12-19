# Progress

Dated log, newest first. Write one entry for every session that changed anything: what changed, how it was verified, what wasn't verified, and what's next. Keep entries short and put the details in commits and docs. For work before 2026-12-18, the per-phase notes are in `docs/archive/WORKLOG.md`.

## 2026-12-18: Claude Code operating system

- Read the whole repo and replaced the 41 KB CLAUDE.md with a short one, plus `.claude/rules` (product, engineering, design, workflow), four agents (product-strategist, software-architect, ux-critic, qa-reviewer) and three skills (product-discovery, ship-feature, product-review).
- New docs: PRODUCT, ARCHITECTURE, CURRENT_STATE, ROADMAP, BACKLOG, DECISIONS, PROGRESS. Moved the recommendation spec to `docs/`, and the April worklog and audit to `docs/archive/`.
- Verified: backend type-check passes; Prisma schema valid; iOS target build succeeds; the app launches in the simulator (login screen, light / dark / largest text).
- Not verified: anything past login, because the local DB and venue data are missing (B-01).
- No product code changed.
- Next: B-01 (needs founder input on venue data), then B-02 and B-03.

## 2026-04-12: Recommendation engine and close friends map (from git and the archived worklog)

- Recommendation engine phases P0 to P11 in one day: schema, preferences and favorites APIs, profile completion UI, presence (backend and iOS), social / crowd / barfit scoring, assembly, iOS UI, demographics refactor.
- Close friends map: schema, sharing toggle, heartbeat upsert, locations endpoint with reciprocity and staleness, iOS map, opt-in card, toggle with confirmation.
- Verified then: simulator builds succeeded, and curl tests passed with seeded test users.

## 2026-03-20

Profile editing, QR code add and scan, UX changes, a pull-to-refresh fix, and research on live location sharing.

## 2026-02-22

Close friends logic, a friendship UI bug, map work, and a venue seed migration.

## 2026-01-29 to 2026-02-01

Initial backend, first migrations, and first iOS steps.
