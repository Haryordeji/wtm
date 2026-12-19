---
name: product-discovery
description: Structured evaluation of a WTM product opportunity or feature idea - from the user problem through competitors, options and tradeoffs to a recommendation, intended UX and acceptance criteria. Use when deciding whether and how to build something new, rethinking an existing feature, or when asked "should we build X" or "what should WTM do about Y".
argument-hint: "<opportunity or feature idea>"
---

# Product discovery: $ARGUMENTS

Evaluate this opportunity for WTM and end with a recommendation that someone could build from. Apply `.claude/rules/product.md` throughout. Read `docs/PRODUCT.md` and `docs/DECISIONS.md` first, so you don't re-decide settled questions without new evidence.

## 1. Understand the user problem

- Who exactly (be specific about the person and situation), when (the moment), and what job they're trying to get done.
- How they solve it today, and what's painful about that.
- How often it happens, and how much it matters when it does.
- Evidence: label each claim *verified* (source), *assumed*, or *unknown*. There's no user research in the repo yet, so most of this will be assumed. Say so plainly.

## 2. Existing solutions and competitors

Delegate to the **product-strategist** agent with a focused brief: the problem from step 1, and a request for live research on direct competitors and the "good enough" alternatives (group chats, Snap Map, Find My, Instagram, Google Maps and similar). Ask for sources and dates. From the result, note what each does well and where the real gap is, if there is one.

## 3. Possible approaches

List at least three genuinely different approaches, always including:
- the smallest version that tests the core value,
- "don't build it" or "cut something instead", if that's viable,
- the ambitious version.

Check what already exists in the code that could be reused or should be removed (`docs/ARCHITECTURE.md`).

## 4. Tradeoffs

Score each approach on user value, retention, differentiation, cost (build plus maintenance), privacy and safety risk, and density dependence (does it work with zero friends out and tens of users?). For anything touching the schema, API contracts, jobs or dependencies, ask the **software-architect** agent for a feasibility and cost read. Run it in parallel with step 2 when possible.

## 5. Recommend

Pick one approach. State why it wins, what you're giving up, the main risk, and what evidence would change the call. If it changes what WTM fundamentally is (target user, core loop, cutting a core feature), mark it **Proposed** for the founder rather than deciding.

## 6. Define the user experience

Write the journey step by step: entry point, each screen or sheet, the primary action at each step, and the exit. Cover the loading, empty, error, permission-denied and first-run states. Draft the key copy. Have the **ux-critic** agent review the journey description against `.claude/rules/design.md` before you finalize it.

## 7. Acceptance criteria

Write testable criteria (a checklist, or Given/When/Then), including:
- the happy path,
- edge and empty states,
- privacy (who can and can't see what),
- accessibility (Dynamic Type, VoiceOver labels),
- how each criterion will be verified (curl, simulator steps, automated test).

## Record the outcome

- Save the brief as `docs/discovery/<YYYY-MM-DD>-<slug>.md` (steps 1 to 7, concise).
- Add a DECISIONS.md entry (Accepted, or Proposed if it needs the founder).
- Add or re-rank BACKLOG.md items with "done when" taken from step 7, and update ROADMAP.md if it changes a milestone.
- Reply to the user with the recommendation in three to five lines, the link to the brief, and any question that blocks the decision.
