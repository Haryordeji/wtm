# WhatsTheMove — UX Audit

Screens audited in launch order. Each finding includes file path, line number,
severity (critical / medium / minor), and a suggested fix.

---

## 1. RegisterView
**File:** `WhatsTheMove/Authentication/RegisterView.swift`

### INPUT BEHAVIOR

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 1 | 43–48 | minor | Phone field missing `.textContentType(.telephoneNumber)` — LoginView has it (line 44 of LoginView). Inconsistent autofill behaviour. | Add `.textContentType(.telephoneNumber)` to the phone `FormField` call. |
| 2 | 110, 122 | medium | Both `SecureField` password fields have no show/hide toggle. Users cannot verify what they typed before submitting. | Add a `@State private var showPassword = false` and a Button with eye icon that toggles between `SecureField` and `TextField`. |
| 3 | 63–74 | minor | First/Last name `FormField` uses `autocapitalization: .words` (the default), but `FormField` itself defaults to `.words` (line 244). No explicit override needed, but there is no `autocorrectionDisabled()` — autocorrect will mangle unusual names. | Add `autocorrectionDisabled()` to name `FormField` calls. |
| 4 | N/A | minor | No return-key field chaining. After filling Phone, pressing Return on the software keyboard does nothing useful — focus does not advance to Handle, then First Name, etc. | Add `@FocusState` with an enum for each field; use `.onSubmit` to advance focus. |
| 5 | 77–82 | minor | Age is a free `TextField` with `.numberPad`. The number pad has no Return key so dismissal requires tapping elsewhere. Also allows implausible values (e.g. 0, 999). | Switch to a `Stepper` or `Picker` for age (range 18–99), or keep `numberPad` but add a toolbar Done button above the keyboard. |

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 6 | 143–148 | medium | `authManager.errorMessage` is never cleared between submission attempts. If a first attempt fails with "Handle taken", retrying with a different handle still briefly shows the old error. | Call `authManager.clearError()` at the top of `register()` (before the async call), or when any field changes. |
| 7 | 135–140 | minor | Inline validation message (`validationMessage`) and the API error message (`authManager.errorMessage`) are both shown in the middle of the form, not near the relevant field. Confusing when both appear simultaneously. | Display field-level errors directly beneath the relevant field. Reserve the mid-form area for API-only errors. |
| 8 | N/A | medium | No network failure retry option. If registration fails due to a transient network error the user must tap "Create Account" again with no guidance. | Show a specific message for network errors ("Check your connection and try again") and keep the button enabled after failure. |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 9 | 152–168 | minor | Loading spinner replaces the button label but the button remains the same size — good. However no spinner is shown if `canRegister` is false while loading (edge case). Already well-handled overall. | No change needed. |
| 10 | 232 | medium | After successful registration the sheet simply dismisses with no confirmation. The user is dropped back to LoginView with no feedback that they are now registered. | Show a brief success toast or navigate directly to `MainTabView` (AuthenticationManager already sets `isAuthenticated = true`, so the root view should handle this). |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 11 | 175–181 | minor | Cancel toolbar button correctly dismisses. No issue. | — |
| 12 | 232 | medium | Post-registration destination: view dismisses back to LoginView. If `AuthenticationManager.isAuthenticated` flips to `true` the root content view should automatically swap to `MainTabView` — confirm this is wired up in the root. | Verify root `ContentView` (or `TheMoveApp`) observes `authManager.isAuthenticated` and shows `MainTabView` when true. |

---

## 2. LoginView
**File:** `WhatsTheMove/Authentication/LoginView.swift`

### INPUT BEHAVIOR

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 13 | 56–60 | medium | Password `SecureField` has no show/hide toggle. Login password is the one most likely to be mistyped (especially on first login after registration). | Same eye-icon toggle as RegisterView fix above. |
| 14 | N/A | minor | No `.onSubmit` on the password field to trigger login. User must lift finger and tap the button. | `.onSubmit { login() }` on the password `SecureField`. |
| 15 | 42–47 | minor | `.textContentType(.telephoneNumber)` is present — good. `.textContentType(.password)` is present on the password field — good. Consistent with system autofill. | — |

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 16 | 64–68 | medium | Same as RegisterView: `authManager.errorMessage` persists between attempts. "Wrong password" from attempt 1 stays visible while the user types attempt 2. | Call `authManager.clearError()` at the start of the login action, or on any field change via `.onChange`. |
| 17 | 115–116 | minor | `canLogin` only checks `!phoneNumber.isEmpty && !password.isEmpty`. A single space satisfies it. No minimum length gate. | Add `.trimmingCharacters(in: .whitespaces).isEmpty` checks, or a minimum character count. |
| 18 | N/A | minor | No inline hints. If user submits blank fields the button is just disabled — no message explaining why. First-time users won't know why the button is grey. | Show a soft hint ("Enter your phone number and password") once the user has interacted with the form at least once. |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 19 | 73–77 | minor | Loading ProgressView shown correctly inside button. No issue. | — |
| 20 | 86–88 | minor | Button turns grey when disabled — good. | — |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 21 | 108 | minor | `.navigationBarHidden(true)` is correct for the root login screen. No issue. | — |
| 22 | 109–110 | minor | RegisterView presented as a sheet — user can swipe to dismiss mid-registration and return safely. Good. | — |

---

## 3. Main Tab Bar
**File:** `WhatsTheMove/MainTabView.swift`

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 23 | 12–33 | minor | Three tabs: "For You", "Close Friends", "Profile". Tab order puts "Close Friends" in the centre (index 1). This is a discovery-first feature; arguably "Profile" (index 2) should be centre and "Close Friends" last. | Consider reordering to: For You → Profile → Close Friends, or add a badge on Close Friends when there are pending requests. |
| 24 | 34 | minor | `.tint(.tmOrange)` applies to tab icons — consistent. No issues. | — |

---

## 4. RecommendationView (For You tab)
**File:** `WhatsTheMove/RecommendationView.swift`

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 25 | 97–113 | minor | Error state shown with retry button — good pattern. | — |
| 26 | 177 | minor | Fallback error message is a generic "Failed to load recommendations". API errors have `.errorDescription` which is more specific — already used on line 106. Good. | — |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 27 | 92–95 | minor | Centred ProgressView while loading — good. | — |
| 28 | 51–54 | minor | Pull-to-refresh via `.refreshable` — good. | — |
| 29 | 115–125 | minor | Bar card list with consistent spacing — good. | — |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 30 | 118–120 | minor | Tapping a bar card centres the map — good. | — |
| 31 | 133–149 | minor | Camera animates to selected bar — good. | — |

**No critical or medium issues in this screen.**

---

## 5. ProfileView (Profile tab)
**File:** `WhatsTheMove/ProfileView.swift`

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 32 | 15, 308 | **critical** | `errorMessage` state variable is defined and set on fetch failure, but is never rendered anywhere in the view. The user sees a stale list or nothing, with no error message. | Add an error banner or alert: `if let msg = errorMessage { Text(msg).foregroundColor(.red) }` near the top of the ScrollView content. |
| 33 | 352 | **critical** | `fetchCloseFriendships()` errors are caught and printed but not surfaced. Same problem as above. | Fold close-friendship errors into the same `errorMessage` state, or show a separate inline error. |
| 34 | 368, 380, 397, 411 | medium | All four friend/close-friend action handlers (accept, decline ×2) set `errorMessage` on failure, but again `errorMessage` is never displayed. Double-whammy with issue #32. | See fix for #32 — rendering `errorMessage` in the view body fixes all of these simultaneously. |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 35 | 44 | medium | Loading spinner only shown when `users.isEmpty && isLoading`. During a pull-to-refresh when the list already has data, no spinner is shown at all — the list just silently re-populates. | Show a subtle inline spinner (e.g. in the navigation title area) during any reload, not just the initial empty load. |
| 36 | 358–414 | medium | Accept/Decline request buttons have no loading state. If the API call takes 1–2 s the user can tap the button multiple times, firing duplicate requests. | Add per-row `isLoading` state (or disable the whole requests section) while an action is in flight. |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 37 | 86–91 | minor | Search sheet with `onDismiss` reload — good (just fixed). | — |
| 38 | 98–109 | minor | UserProfileCard sheet binds to `selectedUser` with index lookup — good pattern. | — |

---

## 6. CloseFriendsView
**File:** `WhatsTheMove/ClosefriendsView.swift`

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 39 | 99–111 | minor | Error state with retry button — good. | — |
| 40 | 148–152 | minor | Distinguishes `APIError` from generic errors — good. | — |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 41 | 134 | minor | `.frame(height: 140)` is hard-coded on the close-friends panel. On iPhone SE (320 pt wide) or in landscape the horizontal scroll area may clip. | Use `.frame(minHeight: 120, idealHeight: 140)` or derive height from content. |
| 42 | 112–122 | minor | Empty state is helpful and styled consistently — good. | — |

### NAVIGATION

No issues. Root tab view, pull-to-refresh works.

---

## 7. UserSearchView (sheet from Profile)
**File:** `WhatsTheMove/UserSearchView.swift`

### INPUT BEHAVIOR

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 43 | 29–31 | minor | Search field has `.autocapitalization(.none)` and `.autocorrectionDisabled()` — correct for handle search. | — |
| 44 | 119–122 | minor | 2-character minimum before search fires — good UX. | — |

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 45 | 130 | medium | Search API errors are caught and printed to console only. The results array is set to `[]`, so the view shows "No users found" when the real cause is a network error. Misleading. | Catch the error into a local `@State var searchError: String?` and show it in place of the "No users found" message. |

### BUG

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 46 | 103–104 | **critical** | `friendshipIdMap` and `closeFriendshipIdMap` are keyed by `user.backendId` (set in ProfileView). Inside `UserSearchView`, the lookup uses `user.id.uuidString` — which is the *ephemeral local UUID*, not the backend ID. The maps will never return a value; friendship status is always treated as absent when opening a UserProfileCard from search. | Change line 103–104 to use `user.backendId` as the key: `friendshipIdMap[user.backendId]` and `closeFriendshipIdMap[user.backendId]`. |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 47 | 54–56 | minor | Loading indicator while searching — good. | — |
| 48 | 57–68 | minor | Prompt shown when search box is empty — good. | — |
| 49 | 70–79 | minor | "No users found" empty state — good, but see issue #45 (could be a network error masquerading as empty). | — |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 50 | 94–97 | minor | Cancel button in toolbar — good. | — |
| 51 | 99–113 | minor | UserProfileCard presented as sheet from search results — good. | — |

---

## 8. UserProfileCard (modal sheet)
**File:** `WhatsTheMove/UserProfileCard.swift`

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 52 | 64–70 | minor | Inline error message in red text — good. | — |
| 53 | 383–385 | minor | Distinguishes `APIError` from generic — good. | — |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 54 | 75–82 | minor | ProgressView replaces action buttons while loading — effectively prevents double-tap. Good pattern. | — |
| 55 | 97–115 | minor | Status badges colour-coded and conditional — good. | — |

### BUTTON STATES

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 56 | 123–241 | minor | Action buttons are replaced by a ProgressView while `isLoading` is true (lines 75–82), which prevents interaction. However, there is no explicit `.disabled(isLoading)` modifier on the buttons themselves. If SwiftUI renders both paths simultaneously during a state transition, a second tap could fire. | Add `.disabled(isLoading)` to each action button as a belt-and-suspenders guard. |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 57 | 88–90 | minor | Done button dismisses correctly. | — |
| 58 | 257–368 | minor | All action paths call `dismiss()` after completion — good. | — |

---

## 9. EditProfileView (sheet from Profile)
**File:** `WhatsTheMove/EditProfileView.swift`

### INPUT BEHAVIOR

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 59 | 45–54 | minor | Handle field has `textInputAutocapitalization(.never)` and `autocorrectionDisabled()` — correct. | — |
| 60 | 57–62 | minor | Age uses `.numberPad` — correct. Needs a toolbar Done button to dismiss the keyboard (`.numberPad` has no Return key). | Add a `.toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { focusedField = nil } } }`. |
| 61 | 37, 39 | minor | First/Last name `FormField` calls inherit the default autocapitalization (`.words`), but no `autocorrectionDisabled()` — autocorrect will mangle uncommon names. | Add `autocorrectionDisabled: true` parameter to `FormField` for name fields. |

### ERROR HANDLING

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 62 | 83–88 | minor | Inline error message displayed in red below the Save button — good. | — |
| 63 | 140–151 | minor | Validation is duplicated between `canSave` (lines 127–133) and `save()` (lines 135–151). Not a UX bug — the user never sees both paths simultaneously — but the guard in `save()` could be removed since `canSave` gates the button. | Remove the redundant guard checks in `save()` or replace with `assert(canSave)`. Not urgent. |

### VISUAL POLISH

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 64 | 90–106 | minor | Save button shows ProgressView while saving and turns grey when `!canSave` — correct. | — |

### NAVIGATION

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 65 | 115–119 | minor | Cancel toolbar button — good. | — |
| 66 | 166 | minor | `dismiss()` called after successful save — good. | — |

**No critical or high-severity issues in this screen.**

---

## 10. CollegePicker (sheet from Register / Edit Profile)
**File:** `WhatsTheMove/CollegePicker.swift`

| # | Line | Severity | Issue | Suggested Fix |
|---|------|----------|-------|---------------|
| 67 | 8–13 | **critical** | Only 20 hardcoded colleges. Any user whose college is not on this list cannot complete registration — the college field is required and there is no free-text fallback. | Add an "Other / type your own" row at the bottom of the list that opens a `TextField` overlay, or allow free-text entry when no match is found via search. |
| 68 | 18–25 | minor | No empty-state message when search returns 0 results. The List is simply empty, leaving the user confused. | Add `if filteredColleges.isEmpty { Text("No colleges match "\(searchText)"").foregroundColor(.gray) }` inside the List. |
| 69 | 31–33 | minor | Tapping a college immediately sets selection and dismisses. This is good UX for a definitive selection, but there is no "confirm" step — a mis-tap requires reopening the picker. | Acceptable as-is; note as minor. Alternatively, keep selection highlighted and require the Done button to confirm. |

---

## Summary by Severity

### Critical (blocks user action)
| # | Screen | File | Line | Issue |
|---|--------|------|------|-------|
| 67 | CollegePicker | `CollegePicker.swift` | 8–13 | Only 20 colleges — users with unlisted schools cannot register |
| 46 | UserSearchView | `UserSearchView.swift` | 103–104 | Wrong map key (`user.id.uuidString` vs `user.backendId`) — friendship status never resolves in search |
| 32 | ProfileView | `ProfileView.swift` | 15, 308 | `errorMessage` defined but never rendered — fetch errors are invisible |
| 33 | ProfileView | `ProfileView.swift` | 352 | Close-friendship fetch errors also silently swallowed |

### Medium (significant friction)
| # | Screen | File | Line | Issue |
|---|--------|------|------|-------|
| 2 | RegisterView | `RegisterView.swift` | 110, 122 | No password show/hide toggle |
| 6 | RegisterView | `RegisterView.swift` | 143–148 | Old API error persists across re-submissions |
| 8 | RegisterView | `RegisterView.swift` | — | No network-failure retry guidance |
| 10 | RegisterView | `RegisterView.swift` | 232 | No success feedback after registration |
| 12 | RegisterView | `RegisterView.swift` | 232 | Post-registration destination needs verification |
| 13 | LoginView | `LoginView.swift` | 56–60 | No password show/hide toggle |
| 16 | LoginView | `LoginView.swift` | 64–68 | Old API error persists across re-submissions |
| 35 | ProfileView | `ProfileView.swift` | 44 | No loading indicator during pull-to-refresh |
| 36 | ProfileView | `ProfileView.swift` | 358–414 | Accept/Decline buttons have no loading/disabled state |
| 45 | UserSearchView | `UserSearchView.swift` | 130 | Search API error shown as "No users found" instead of an error message |

### Minor (polish)
| # | Screen | File | Line | Issue |
|---|--------|------|------|-------|
| 1 | RegisterView | `RegisterView.swift` | 43–48 | Phone field missing `.textContentType(.telephoneNumber)` |
| 3 | RegisterView | `RegisterView.swift` | 63–74 | Name fields missing `autocorrectionDisabled()` |
| 4 | RegisterView | `RegisterView.swift` | — | No return-key focus chaining |
| 5 | RegisterView | `RegisterView.swift` | 77–82 | numberPad has no Done button; age needs bounds |
| 7 | RegisterView | `RegisterView.swift` | 135–148 | Validation + API errors shown in same spot, unindicated |
| 14 | LoginView | `LoginView.swift` | — | No `.onSubmit` to trigger login from keyboard |
| 17 | LoginView | `LoginView.swift` | 115–116 | `canLogin` doesn't trim whitespace |
| 18 | LoginView | `LoginView.swift` | — | No hint explaining why button is disabled |
| 23 | MainTabView | `MainTabView.swift` | 12–33 | Tab order: Close Friends at index 1 may not be ideal |
| 34 | ProfileView | `ProfileView.swift` | 368–411 | Action errors set but not displayed (fixed by #32) |
| 41 | CloseFriendsView | `ClosefriendsView.swift` | 134 | Hard-coded panel height may clip on small devices |
| 56 | UserProfileCard | `UserProfileCard.swift` | 123–241 | Buttons not explicitly `.disabled(isLoading)` |
| 60 | EditProfileView | `EditProfileView.swift` | 57–62 | numberPad needs toolbar Done button |
| 61 | EditProfileView | `EditProfileView.swift` | 37, 39 | Name fields missing `autocorrectionDisabled()` |
| 63 | EditProfileView | `EditProfileView.swift` | 140–151 | Validation logic duplicated in `canSave` + `save()` |
| 68 | CollegePicker | `CollegePicker.swift` | 18–25 | No empty-state message for zero search results |
