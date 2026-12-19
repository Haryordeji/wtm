# Engineering rules

Derived from the code as of 2026-12-18. When code and these rules disagree, follow the code's established pattern and fix the rule. `docs/ARCHITECTURE.md` has the full map.

## General

- Follow the patterns already here. Don't introduce a new architecture (view models, repositories, DI containers, new state libraries) for one feature. Propose it to the software-architect agent first if you think the codebase needs it.
- Make the smallest change that fully solves the problem. Remove code you replace. Extract shared helpers on the third copy, not the second. The Haversine helper is already at three (`venue.controller.ts`, `presence.controller.ts`, `recommendation.service.ts`), so extract it the next time you touch one of them.
- Readable over clever. Comments explain why, not what. The repo's habit of explaining trade-offs in comments (see `presence.controller.ts`) is good; keep it.

## iOS (`WhatsTheMove/`)

- SwiftUI only. Deployment target iOS 18.5, Swift 5 language mode, no third-party packages so far. Adding one follows the dependency rules at the end of this file.
- **App-wide state**: `@Observable` singletons (`AuthenticationManager.shared`, `LocationManager.shared`) injected in `TheMoveApp` with `.environment(...)` and read with `@Environment(Type.self)`. Don't add singletons for screen state.
- **Screen state**: `@State` in the view. Load data in `@MainActor` async functions that call `APIClient.shared`, triggered from `.task` or `.refreshable`. Long-running loops go inside `.task` so they cancel on disappear (pattern: `ClosefriendsView.swift`).
- **Networking**: every request goes through `Networking/APIClient.swift`. Response DTOs live in `APIModels.swift` (Codable, decoded with `convertFromSnakeCase`) and map into domain types in `Models.swift` with `toX()` functions. Views use domain types, not DTOs. Throw and handle `APIError`; 401 already logs out.
- **Files**: one main type per file, with a header comment and `// MARK: -` sections. Keep a `#Preview` with the environment objects injected. Three views are already about 600 lines (`RecommendationView`, `ProfileCompletionView`, `ProfileView`). Extract subviews before adding to them.
- **Adding a Swift file**: the project uses classic groups, so a new file must be added to `project.pbxproj` (file reference, build file, group, Sources phase) or it won't compile. Edit it carefully and build right away to confirm. Prefer an existing file when the code belongs there.
- **Concurrency**: mutate UI state on the main actor. Don't add new Sendable warnings. The existing one in `LocationManager` is known.
- **Secrets**: tokens only in Keychain (`KeychainHelper`). Never in UserDefaults or logs.

## Backend (`wtm-backend/whatsthemove-backend/`)

- **Layers**: `routes/*.routes.ts` (paths + `authenticateToken`) call `controllers/*.controller.ts` (validate input, query, shape the response), which use `services/*` (domain logic like scoring, graph and caches), with `jobs/*` for batch recomputes started from `server.ts`. `constants/*` holds tunables and closed sets. Import Prisma from `utils/prisma.util`.
- **Naming**: kebab-case file names with a role suffix (`friend.controller.ts`); camelCase functions; SCREAMING_SNAKE constants and error codes.
- **API conventions**: REST under `/api`; camelCase JSON; errors as `{ error: { message, code } }` with honest status codes (400 bad input, 401 no or bad auth, 403 not allowed, 404 missing, 500 unexpected). Validate at the controller boundary and type-check request values explicitly. Closed sets live in `constants/` with `isValidX` helpers, and their ids must stay stable because the affinity matrices key on them.
- **Back-compat**: an installed iOS build decodes these responses. Add fields freely, but don't rename or remove one until the iOS code that reads it has shipped a replacement.
- **Handlers**: async, with try/catch, `console.error('<Action> error:', error)`, and a 500 envelope. Never return stack traces or internal messages to clients outside development.
- **Database**: Prisma models in camelCase with `@map` / `@@map` to snake_case columns and plural tables; uuid ids; `onDelete: Cascade` foreign keys; `createdAt` / `updatedAt`. Use `prisma.$transaction` when several writes must agree (see `favorite-bar.controller.ts`).
- **Migrations**: every schema change goes through `npx prisma migrate dev --name <snake_case_name>` against the local DB, and the migration SQL gets committed. Never edit an applied migration. Destructive changes (dropping columns or tables, rewriting data, `prisma migrate reset`) are fine on local dev data; record schema removals in DECISIONS.md. On any other database they need the user's OK.
- **Jobs and caches** are in-process (`setInterval`, `Map`) and assume a single server (DECISIONS D-002). Anything that must survive restarts or run on multiple instances needs a decision first.

## Security and privacy

- Location, presence, the friend graph, phone numbers and demographics are sensitive. Collect, store and return the minimum.
- Every endpoint that returns data about another user checks the relationship (friend or close friend) on the server. Never rely on the client to filter.
- Never log request bodies, passwords, tokens, phone numbers or coordinates.
- Secrets live only in `.env` (gitignored), with keys documented in `.env.example`. Never commit `.env`, tokens or `bars.csv`. Don't put real tokens into commands that get saved as permission rules.
- `/api/debug/*` must never be reachable in production.

## Performance

Scale today is tiny. Full venue scans per heartbeat and per recommendation, and the N+1 queries in user search, are acceptable until measurements say otherwise. Don't optimize speculatively, but don't add per-request work that grows with total users.

## Testing and verification

- There are no automated tests yet. The minimum for every change is:
  - Backend: `npx tsc --noEmit`, then exercise each changed endpoint with curl against the local server and check status codes and bodies, including the failure cases.
  - iOS: the target build (command in CLAUDE.md), then run the changed flow in the simulator and capture screenshots of the changed states.
- Add automated tests where logic is pure and bugs would stay silent: scoring, friend tiers, validation, date and staleness math. Pick the runner once (backlog B-11) and record it in DECISIONS.md. Adding an iOS test target means editing the project file, so propose it first.
- Report exactly what you ran and what happened. "Should work" isn't verification.

## Dependencies

Keep them few. Every new dependency gets a line in DECISIONS.md: what it replaces, why, and its maintenance status. Dev-only tooling is fine to add. Ask the user before adding any runtime SDK or service that receives user data (analytics, crash reporting, maps, SMS, auth providers). `npm install` must keep `package-lock.json` in sync. Commit both.
