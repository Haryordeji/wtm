# Workflow rules

How work moves from idea to done in this repo. CLAUDE.md has the session-start steps and the ask-first list. This file has the detail.

## The loop

1. **Orient.** Know the state (CURRENT_STATE, BACKLOG, `git status`, recent log) before changing anything.
2. **Choose.** Take the user's task, or the top unblocked backlog item. If a newer finding outranks it, re-rank the backlog first and say why.
3. **Research.** Read the code you'll touch and the closest existing example of the same kind of change. For unfamiliar Apple or library APIs, read the official docs before writing code. Don't guess at API behavior.
4. **Plan.** For anything that touches more than two files, the schema, an endpoint contract, a user flow, or a dependency, write a short plan: the goal, milestones, risks, and how each milestone gets verified. Share the plan for big work, but only wait for approval when it hits the ask-first list in CLAUDE.md.
5. **Build in milestones.** Each milestone leaves the app building and working. The usual order for a full-stack feature (it's how the April work was done): schema and migration, then endpoint, curl-verified, then iOS models and APIClient, then UI, then states and accessibility.
6. **Verify.** Run the checks in `engineering.md` for each milestone, not only at the end.
7. **Review independently.** See below.
8. **Fix.** Address every finding, or write down why not (BACKLOG or DECISIONS). Re-run the checks after fixes.
9. **Document and continue.** Update the docs (the list in CLAUDE.md), report to the user, then move to the next backlog item unless the session was scoped to one task.

Use the `ship-feature` skill for any feature beyond a small fix. It runs this loop.

## Independent review

- **qa-reviewer**: after every non-trivial change, always.
- **ux-critic**: any UI change, with screenshots.
- **software-architect**: schema, API contract, jobs or caches, new dependencies, or cross-cutting refactors.
- **product-strategist**: before committing to a sizable feature, or when cutting or reshaping one.

Give reviewers the goal, the acceptance criteria, the changed files, and how to run things. Don't give them your conclusions; the point is a read that isn't anchored on yours. Run independent reviews in parallel.

## Verification language

End each piece of work with:
- **Verified**: what, and the exact command or steps used.
- **Not verified**: what, and why (for example, no DB or no real device).

Never call something working, fixed or done based on reading code alone.

## Backlog and decisions

- Backlog entries follow the format at the top of `docs/BACKLOG.md`: ID, size, why, a testable "done when", and status. Blocked items say exactly what they need and from whom.
- If you're blocked on the user, record it, move to the next unblocked item, and batch your questions into one message instead of interrupting for each.
- Decisions follow the template in `docs/DECISIONS.md`. Record the reasons and the rejected alternatives, not just the outcome.

## Git

- Work on the `revival` branch and commit each verified milestone there (the founder's instruction, 2026-12-18). Use the existing message style: `[feat] - ...`, `[bugfix] - ...`, `[chore] - ...`.
- One logical change per commit. Don't mix unrelated cleanup into a feature commit.
- Never push, force-push, rewrite history or delete branches without asking.
- Don't commit `.env`, `bars.csv`, tokens, build output or Xcode user state.

## Local environment

- Backend: Postgres must be running, with the DB from `DATABASE_URL` created, migrated and seeded. Start the dev server in the background, stop it when you're done, and stop only processes you started.
- Test data: create clearly fake test accounts. Never point tests at a non-local environment.
- iOS: build by target (CLAUDE.md). For screenshots, boot a simulator, install, launch, capture, then put appearance and text size back the way you found them.

## End of session

Before you stop:
- The tree builds.
- Docs are updated (CURRENT_STATE, BACKLOG, PROGRESS, and DECISIONS if needed).
- No servers or simulators you started are left running.
- Anything half-done is flagged at the top of the newest PROGRESS entry and on its backlog item.
