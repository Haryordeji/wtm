# QR Quick Add — Research Findings

## QR CODE CONTENT

### What data should the QR code encode?

**Encode the user's `backendId` (UUID) as a custom URL scheme deep link:**

```
whatsthemove://add/<backendId>
```

Example: `whatsthemove://add/f47ac10b-58cc-4372-a567-0e02b2c3d479`

Rationale:
- The existing friend request API (`POST /api/friends/request`) takes `userId: String` — it requires the backend UUID, **not** the handle. Encoding only the handle would require an extra lookup round-trip (search → get ID → send request). Encoding the backendId eliminates that hop.
- A URL scheme (`whatsthemove://`) is the idiomatic iOS deep-link format. It also future-proofs the feature: the same QR code works if someone screenshots and re-scans it later, or if we want to support `onOpenURL` handling from outside the app.
- **Do not encode** just the raw UUID string with no prefix — it can't be distinguished from arbitrary QR codes the scanner might see.
- The URL scheme `whatsthemove` is not yet registered in Info.plist; it needs to be added.

### Static or dynamic?

**Static.** The backendId is immutable (set at registration, never changes). No server involvement needed to generate or rotate the code. Generate it client-side on the fly from `authManager.currentUser` data.

---

## iOS IMPLEMENTATION

### QR scanning framework

**Recommendation: AVFoundation directly (no third-party package).**

- The project has **zero third-party Swift packages** today. Adding CodeScanner (a popular SPM wrapper) would work but introduces a dependency for roughly 30 lines of AVFoundation code.
- iOS 18.5 (the project's deployment target) has `AVCaptureMetadataOutput` with `AVMetadataObjectTypeQRCode` — fully capable native scanning.
- Alternative: `Vision` + `VNDetectBarcodesRequest` (works on still images too). Slightly more complex but useful if we ever want to scan from photo library.
- **Decision:** native AVFoundation `UIViewRepresentable` wrapper. No SPM dependency needed.

### QR code image generation

**`CoreImage.CIFilter(name: "CIQRCodeGenerator")`** — built into iOS, no packages required.

```swift
func makeQRCode(from string: String) -> UIImage? {
    guard let data = string.data(using: .isoLatin1),
          let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
    filter.setValue(data, forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let ciImage = filter.outputImage else { return nil }
    let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
    return UIImage(ciImage: scaled)
}
```

Output is a crisp, high-res QR image suitable for full-screen display.

### Where does "My QR Code" live in the UI?

**A sheet triggered from a new toolbar button on the Profile tab.**

- ProfileView already has `.topBarTrailing` (search icon + loading spinner) and `.topBarLeading` (logout).
- Add a QR icon (`qrcode` SF Symbol) to `.topBarTrailing` alongside the existing search button.
- Tapping it presents a `QRCodeSheet` as a `.sheet`.

### QR sheet layout

**Single sheet with two tabs/segments: "My Code" | "Scan".**

- "My Code" tab: displays the user's QR code centred on screen with their display name and @handle below it.
- "Scan" tab: live camera viewfinder with a scan-area overlay.
- A `Picker` with `.segmented` style at the top acts as the toggle.
- This keeps everything in one modal, mirrors the pattern used by Snapchat and BeReal, and avoids two separate sheets.

### What happens after a successful scan?

**Show a confirmation step — don't auto-send.**

1. Scanner reads the QR code and extracts the backendId from the URL.
2. Call `APIClient.shared.getUserById(backendId)` to fetch the target user's profile. This validates the ID is real and gets display data (name, @handle, college, age).
3. Present a `UserProfileCard` sheet (already exists in the codebase) over the scanner sheet. The user sees who they're about to add and taps "Add Friend."
4. On confirm, call `APIClient.shared.sendFriendRequest(userId: backendId)` — same endpoint used by `UserSearchView`.
5. On success, dismiss the sheet and show a brief success toast/banner.

Auto-sending without confirmation is a bad UX when phone cameras are in pockets or someone accidentally scans.

---

## BACKEND

### Do I need new endpoints?

**No new endpoints required.**

The existing flow covers everything:

| Step | Endpoint | Already exists? |
|------|----------|----------------|
| Validate scanned ID + get profile | `GET /api/users/:userId` via `APIClient.shared.getUserById(_:)` | ✅ Yes |
| Send friend request | `POST /api/friends/request` body `{ userId }` via `APIClient.shared.sendFriendRequest(userId:)` | ✅ Yes |

Both methods are already on `APIClient`. No backend changes needed.

### User model changes?

**None.** The QR code is generated purely client-side from `authManager.currentUser` data (specifically `backendId`, which is available on the authenticated session). No new fields needed on `User` or `UserProfile`.

---

## EDGE CASES

### Already friends
`sendFriendRequest` will return an HTTP error (likely 409 Conflict or a backend message like "already friends"). Handle in the catch block: show a non-error message like "You're already friends with @handle" instead of the generic error banner.

### Request already pending (outgoing)
Same — backend will reject a duplicate request. The `getUserById` response includes `friendshipStatus`; check it before even showing the "Add Friend" button. If status is `pending_outgoing`, show "Request already sent". If `pending_incoming`, show "Accept their request" and call `acceptFriendRequest` instead.

### Scan your own code
The scanned backendId will match `authManager.currentUser?.backendId`. Detect this before the API call and show "That's your own code!" instead.

### Deleted account
`getUserById` will return a 404 or similar error. Handle in the catch block: "Couldn't find this account. The user may have been deleted."

### Camera permission denied
`AVCaptureDevice.authorizationStatus(for: .video)` returns `.denied`. Show an in-sheet message with a "Open Settings" button that deep-links to `UIApplication.openSettingsURLString`. Request permission on first launch of the scan tab via `AVCaptureDevice.requestAccess(for: .video)`.

### Invalid / non-app QR code
If the scanned string doesn't start with `whatsthemove://add/` or the UUID is malformed, ignore it (keep scanning) or show "Invalid QR code" if the user explicitly paused on it.

### No camera / simulator
`AVCaptureDevice.default(for: .video)` returns nil on simulator. Gate the scan tab with a check and show a placeholder message in simulator builds.

---

## FILES TO TOUCH (not planning, just noting scope)

- `Info.plist` — register `whatsthemove` URL scheme + add `NSCameraUsageDescription`
- `ProfileView.swift` — add QR toolbar button + `showingQR` state + `.sheet`
- `QRCodeSheet.swift` (new) — "My Code" / "Scan" segmented sheet
- `QRScannerView.swift` (new) — `UIViewRepresentable` AVFoundation camera wrapper
- `TheMoveApp.swift` — add `.onOpenURL` to handle `whatsthemove://add/<id>` if tapped outside the app (optional, lower priority)
