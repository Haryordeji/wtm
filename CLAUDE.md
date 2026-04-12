# WhatsTheMove

Social discovery app: phone-auth, friends + close friends, bar/venue recommendations near the user.

## Tech stack

- **iOS app** (`WhatsTheMove/`) — SwiftUI, iOS 17+ `@Observable` (Observation framework), MapKit, CoreLocation, AVFoundation (QR scan), CoreImage (QR gen), Keychain (token storage). Single target, no SPM dependencies.
- **Backend** (`wtm-backend/whatsthemove-backend/`) — Node.js + Express 4 (TypeScript), Prisma 5 ORM, PostgreSQL, JWT auth (`jsonwebtoken`), bcrypt (10 rounds), `csv-parse` for venue seed.

## Directory layout

```
wtm/
├── WhatsTheMove/                       # iOS Xcode project
│   ├── WhatsTheMove.xcodeproj
│   └── WhatsTheMove/
│       ├── TheMoveApp.swift            # @main, env injection, root switch
│       ├── MainTabView.swift           # 3 tabs: For You, Close Friends, Profile
│       ├── Models.swift                # Bar, User, UserProfile, status enums
│       ├── Authentication/
│       │   ├── LoginView.swift
│       │   └── RegisterView.swift
│       ├── Networking/
│       │   ├── APIClient.swift         # Singleton, all HTTP calls
│       │   ├── APIModels.swift         # Codable DTOs + .toUser/.toBar mappers
│       │   ├── AuthenticationManager.swift
│       │   ├── KeychainHelper.swift
│       │   └── LocationManager.swift
│       ├── RecommendationView.swift    # Map + bar list ("For You" tab)
│       ├── ClosefriendsView.swift      # Close friends tab (map placeholder)
│       ├── ProfileView.swift           # Profile + friends/requests
│       ├── EditProfileView.swift
│       ├── UserProfileCard.swift       # Modal: friend/close-friend actions
│       ├── UserSearchView.swift
│       ├── CollegePicker.swift
│       ├── QRCodeSheet.swift           # Show + scan QR for quick add
│       └── QRScannerView.swift         # AVFoundation UIViewRepresentable
│
└── wtm-backend/whatsthemove-backend/
    ├── src/
    │   ├── server.ts                   # Express bootstrap, route mounting
    │   ├── routes/                     # auth, user, friend, close-friend, venue
    │   ├── controllers/
    │   ├── middleware/                 # auth (JWT), case-converter (snake→camel)
    │   └── utils/                      # jwt, password (bcrypt), prisma client
    ├── prisma/
    │   ├── schema.prisma
    │   ├── seed.ts                     # reads bars.csv → upserts venues by placeId
    │   └── migrations/
    ├── .env                            # DATABASE_URL, JWT_SECRET, PORT
    └── package.json
```

## Database schema (Prisma → Postgres)

- **User** — `id` (uuid), `phoneNumber` (unique), `passwordHash`, `handle` (unique, case-insensitive checks), `firstName`, `lastName`, `age`, `college`, timestamps.
- **Friendship** — `id`, `requesterId`, `addresseeId`, `status` (`pending`|`accepted`), unique on `(requesterId, addresseeId)`. Cascade delete on User.
- **CloseFriendship** — same shape as Friendship; gated by an existing accepted Friendship.
- **Venue** — `id`, `placeId` (unique, Google Places — upsert key), `name`, `address`, `neighborhood`, `latitude`, `longitude`, `rating`, `totalRatings`, `priceLevel`, `types[]`, `businessStatus` (default `OPERATIONAL`), `phoneNumber`, `website`, `openingHours` (JSON array of strings).
- **Enum** `FriendshipStatus { pending, accepted }`.

## API endpoints

All `/api/*`. Auth: `Authorization: Bearer <jwt>`. Public: `/auth/*` and `/health`. JWT signed with `JWT_SECRET`, 30-day expiry, payload `{ userId }`. Request body keys auto-converted snake→camel by middleware.

| Method | Path | Auth | Description |
|---|---|---|---|
| GET | `/health` | no | Health check |
| POST | `/api/auth/register` | no | Create user, return `{ user, token }`. Validates handle regex `[a-zA-Z0-9_]{3,30}`, age 18-120 |
| POST | `/api/auth/login` | no | Phone+password → `{ user, token }` |
| GET | `/api/users/me` | yes | Current user profile |
| PUT | `/api/users/me` | yes | Update firstName/lastName/age/college/handle (any subset) |
| GET | `/api/users/search?q=` | yes | Search users by handle/firstName/lastName (≥2 chars, max 20). Returns `friendshipStatus` + `closeFriendStatus` per user |
| GET | `/api/users/:userId` | yes | Get user with friendship status (does NOT include `friendshipId`/`closeFriendshipId` — see Known gaps) |
| GET | `/api/friends` | yes | `{ friends, incomingRequests, outgoingRequests }` with `friendshipId` per row |
| POST | `/api/friends/request` | yes | Body `{ userId }` — create pending friendship |
| POST | `/api/friends/accept/:friendshipId` | yes | Accept (only addressee) |
| DELETE | `/api/friends/:friendshipId` | yes | Decline / cancel / unfriend (also cascades close friendship) |
| GET | `/api/close-friends` | yes | `{ closeFriends, incomingRequests, outgoingRequests }` |
| POST | `/api/close-friends/request` | yes | Body `{ userId }` — must already be friends |
| POST | `/api/close-friends/accept/:closeFriendshipId` | yes | Accept |
| DELETE | `/api/close-friends/:closeFriendshipId` | yes | Decline / cancel / remove |
| GET | `/api/venues/recommendations?lat=&lng=` | yes | Top 4 venues. If `lat`/`lng` given, filters within 3 miles (Haversine); falls back to full set if <4 nearby. `matchPercentage` is currently random 60-95 |

Error envelope: `{ error: { message, code } }`. iOS treats 401 as "clear keychain + logout".

## iOS view hierarchy

```
TheMoveApp
└── if isAuthenticated → MainTabView    else → LoginView (+ RegisterView sheet)
    ├── RecommendationView           [tab 0 "For You"]
    │   └── Map (MapKit) + BarCard list
    ├── CloseFriendsView             [tab 1 "Close Friends"]
    │   └── Map placeholder + horizontal close-friend bubble row
    └── ProfileView                  [tab 2 "Profile"]
        ├── EditProfileView (sheet)
        ├── QRCodeSheet (sheet) → QRScannerView → UserProfileCardWrapper
        ├── UserSearchView (sheet) → UserProfileCard
        └── UserProfileCard (sheet, friend/close-friend actions)
```

## Current working state

Fully wired end-to-end:
- Register / Login / Logout (JWT in Keychain, auto-refresh of `currentUser` on launch)
- Edit profile (`PUT /users/me`)
- User search by handle/name
- Friend request lifecycle: send / accept / decline / cancel / remove
- Close friend request lifecycle (gated on existing friendship server-side)
- Venue recommendations on the For You tab (MapKit + 3-mile geo filter, location-aware via `LocationManager`)
- Profile screen aggregates `/friends` + `/close-friends` and overlays close-friend status
- QR code "My Code" generation (`whatsthemove://add/<userId>`) + scanner

## Known gaps / partial / broken

- **`GET /api/users/:userId` does not return `friendshipId` or `closeFriendshipId`** — but `QRCodeSheet.handleScan` reads `apiUser.friendshipId` / `apiUser.closeFriendshipId` and passes them into `UserProfileCardWrapper`. Result: when scanning a QR for someone you already have a pending/accepted relationship with, the resulting card's Cancel/Accept/Remove buttons silently no-op (their `guard let` fails). Fix: have the controller include both IDs, mirroring `/friends` shape.
- **CloseFriendsView map is a placeholder** ("Map coming soon") — only the panel listing close friends from `/api/close-friends` is wired.
- **`matchPercentage` is random** (`Math.random() * 36 + 60`) and reshuffles every call — placeholder until real recommendation scoring lands.
- **`APIClient.baseURL` is hardcoded** to `http://localhost:3000/api` — physical-device testing requires editing this to your Mac's LAN IP.
- **`User.id = UUID()`** in `Models.swift` is auto-generated client-side, with the real backend UUID held separately in `backendId`. Identifiable conformance uses the random UUID, so list identity does not survive `loadData()` rebuilds. Currently harmless because reloads replace the array wholesale.
- **`UserSearchView` fires a request on every keystroke** — no debounce.
- **No tests** in either project.
- **`convertRequestToCamelCase`** middleware exists but iOS already sends camelCase, so it's a no-op for current clients (defensive, not a bug).
- **Migration directory dates start with `20260129`** (year 2026) — a clock-skew artifact from the dev machine, not a problem at runtime.

## Build & run

### Backend

```bash
cd wtm-backend/whatsthemove-backend

# .env required: DATABASE_URL=postgresql://..., JWT_SECRET=..., PORT=3000

npm install
npx prisma migrate dev          # create/apply schema
npm run prisma:seed             # requires bars.csv in this dir
npm run dev                     # nodemon on src/server.ts → http://localhost:3000
```

Other scripts: `npm run build` (tsc → `dist/`), `npm start`, `npm run prisma:generate`, `npm run prisma:studio`.

### iOS app

1. Open `WhatsTheMove/WhatsTheMove.xcodeproj` in Xcode (iOS 17+ deployment target — requires Observation framework).
2. Make sure backend is reachable at the URL in `Networking/APIClient.swift` (`baseURL`). For Simulator → `http://localhost:3000/api` works as-is. For a physical device, set it to your Mac's LAN IP (e.g. `http://192.168.x.y:3000/api`) and add an ATS exception for that host in `Info.plist`.
3. Select an iPhone simulator → ⌘R.
4. Location permission prompt appears on the For You tab; camera permission appears on the QR scan tab.
