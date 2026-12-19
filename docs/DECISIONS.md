# Decisions

Log of non-obvious decisions, newest first. Add one whenever you make a call a future session might question or undo.

Status: **Proposed** (waiting on the founder), **Accepted**, **Superseded by D-xxx**. Entries before 2026-12-18 were recovered from the repo. Their reasons are quoted from where they were written down, and "not recorded" means nobody wrote one down.

Template:

```
## D-0NN YYYY-MM-DD Title (Status)
Context: what prompted it.
Decision: what we're doing.
Why: the reasoning and evidence.
Alternatives: what else was considered.
Consequences: what this makes easier or harder; how to undo.
```

## D-009 2026-12-18 Restructure the Claude Code setup and docs (Accepted)
Context: the old CLAUDE.md was 41 KB of reference, status and history, and parts of it were wrong (see CURRENT_STATE.md issue 16).
Decision: a short CLAUDE.md plus `.claude/rules`, `.claude/agents` and `.claude/skills`. Reference material moved to `docs/ARCHITECTURE.md`, and status to `docs/CURRENT_STATE.md`. `RECOMMENDATION_SPEC.md` moved to `docs/`; `WORKLOG.md` and `CLOSE_FRIENDS_MAP_AUDIT.md` moved to `docs/archive/`.
Why: the founder asked for a durable operating setup. Always-loaded context should be small and true.
Consequences: the old CLAUDE.md is in git at `837091c`. The file moves are Claude's call and easy to revert with `git mv`.

## D-008 2026-04-12 Roaming location gets its own table (Accepted)
Decision: a `UserLocation` table (1:1 with user) instead of extending `Presence`.
Why: Presence's `@@unique([userId, venueId, active])` constraint "is load-bearing for the bar-check-in flow" (`docs/archive/CLOSE_FRIENDS_MAP_AUDIT.md`, risk 1).

## D-007 2026-04-12 Location sharing is all-or-nothing and mutual (Accepted)
Decision: if you don't share, you can't see. The server returns 403 `SHARING_DISABLED`, and opted-out users' coordinates are never stored.
Why: "you share to see" (schema comment and opt-in copy). Keeping the data out of the DB is a "cleaner privacy posture" (`presence.controller.ts` comment).

## D-006 2026-04-12 30-minute staleness for close-friend locations (Accepted)
Decision: `LOCATION_STALE_MINUTES = 30`, versus 15 min for venue presence.
Why: roaming updates come with significant-location-change events, "which can go quiet for a while when the user is stationary" (`constants/presence.ts`). The April audit had recommended reusing 15 min.

## D-005 2026-04-12 Poll the close friends map every 30 s; no push or WebSockets (Accepted)
Why: "30s is acceptable latency... Push would require a whole new infra layer" (`docs/archive/WORKLOG.md`).

## D-004 2026-04-12 Closed-set demographics (Accepted)
Decision: drop high school, replace employer with industry, and limit neighborhood to an NYC id list (`constants/demographics.ts`).
Why: "Swap free-text demographics for closed-set dropdowns" (migration `20260412200000_refactor_user_demographics`). Fixed ids keep the affinity matrices meaningful (inference).

## D-003 2026-04-12 Delete stale presence rows instead of flagging them inactive (Accepted)
Why: two inactive rows for the same user and venue would collide on the unique key (`jobs/presence-cleanup.ts`).

## D-002 2026-04-12 In-process jobs and caches (Accepted)
Decision: `setInterval` jobs and in-memory `Map` caches inside the API process.
Why: an in-memory cache is "fine at MVP scale", and "Moving to a horizontally-scaled deploy means swapping this for Redis" (`services/friend-tier-cache.ts`).
Consequences: running more than one server instance needs a new decision.

## D-001 2026-04-12 Recommendation score = 0.60 social + 0.30 crowd + 0.10 barfit (Accepted)
Source: `docs/RECOMMENDATION_SPEC.md`, `constants/recommendation.ts`. Why these weights: not recorded.
Consequences: with few users the score is mostly empty, and ranking falls back to distance (see PRODUCT.md, tension 1).
