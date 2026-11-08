# 04 · Supabase auth (Google + email code)

**Goal:** let you sign in with Google or a 6-digit email code, backed by Supabase.
Signing in unlocks Groups and nothing else. Without an account the app works
exactly as it does today, and Drive backup keeps working.

**Branch:** `phase/04-auth`

## The hidden coupling: backup sign-in breaks if this is done carelessly

Today's backup uses `google_sign_in ^6.2.1` (`GoogleSignIn(scopes: [driveAppdataScope])`,
`signInSilently()`, `account.authHeaders`). Supabase's native Android flow
needs **v7**, which removes that API. The v7 API looks like this:

- `GoogleSignIn.instance.initialize(serverClientId: …)`, called once.
- `authenticate()`, or `attemptLightweightAuthentication()` for a silent sign-in.
- An identity call returns an ID token **only**.
- Scopes and access tokens come from `account.authorizationClient.authorizationForScopes([...])`,
  which returns null if the scopes aren't granted yet, with `authorizeScopes([...])`
  as the fallback.

So the upgrade **is** a rewrite of `features/backup/data/google_auth.dart`. Do it
once, cleanly, for both consumers.

## Design

```text
GoogleIdentity (google_auth.dart, rewritten)
  ├─ ensureInitialized()              // initialize(serverClientId) once, in main()
  ├─ signIn() → GoogleSignInAccount   // authenticate()
  ├─ silent() → GoogleSignInAccount?  // attemptLightweightAuthentication()
  ├─ idToken(account)                 // for Supabase
  └─ driveHeaders(account)            // authorizationForScopes([driveAppdata]) → auth headers
          ▲                                   ▲
   AccountRepo (new)                     DriveClient (existing; takes headers
   signInWithIdToken(google)             instead of GoogleSignInAccount)
```

**Rules:**
1. `googleAuthProvider` keeps its contract: `GoogleSignInAccount?`, with silent
   sign-in **only** when `backupPrefs.enabled`. The CLAUDE.md rule holds.
2. Signing in for Groups does **not** turn on backup, and turning on backup does
   **not** sign you in to Supabase. Each is offered as a one-tap follow-up
   ("Also back up to Drive?"), never done automatically.
3. Signing out of Groups signs out of Supabase only. Drive backup stays
   connected unless you disconnect it on the Backup page.

## Files

- `pubspec.yaml`: add `supabase_flutter: ^2.18.3` (re-verify on pub.dev).
  Bump `google_sign_in` to `^7.2.0` (re-verify). Check whether `googleapis_auth`
  is still needed once `driveHeaders` returns plain headers.
- `lib/main.dart`:
  - Call `await Supabase.initialize(url:, anonKey:)`, with both values from
    `String.fromEnvironment('SUPABASE_URL')` and `...('SUPABASE_ANON_KEY')`.
  - If either value is empty, skip initialization and hide Groups. Debug builds
    without the defines must still run.
  - Call `GoogleIdentity.ensureInitialized()` before `runApp`.
- `lib/features/backup/data/google_auth.dart`: rewritten as described above.
- `lib/features/backup/data/drive_client.dart`: the constructor takes
  `Map<String,String> headers`, or a header provider, instead of an account.
- New `lib/features/account/`:
  - `data/account_repo.dart`: `signInWithGoogle()`, `sendEmailCode(email)`,
    `verifyEmailCode(email, code)` and `signOut()`. It also upserts `profiles`
    after the first sign-in (display name from the Google account or the email
    local part, editable later).
  - `data/account_providers.dart`:
    - `supabaseClientProvider`.
    - `authSessionProvider = StreamProvider<Session?>` over `onAuthStateChange`,
      seeded with `currentSession`.
    - `isSignedInProvider` (derived).
  - `ui/sign_in_sheet.dart`: an `AppSheet` with "Continue with Google" and
    "Continue with email". The email step is one field, then 6 code boxes with
    paste support, a 60s resend countdown and the error text inline.
  - `ui/account_tile.dart`: the Settings row showing who you're signed in as,
    plus sign out.
- `lib/features/settings/ui/settings_page.dart`: add the account tile under the
  existing Sync section.
- `android/app/src/main/AndroidManifest.xml`: no deep link is needed for OTP.
  The QR invite link in Phase 7 adds an App Link later.

## Supabase and Google Cloud setup (goes in `SETUP.md`)

1. Create a Supabase project (pick a region near your users), and note the URL
   and anon key.
2. In Google Cloud, in the **same** project as the existing Drive OAuth setup:
   - Create a **Web** OAuth client. Its client id is the `serverClientId`, and
     it goes in Supabase.
   - Make sure there is an **Android** client for each SHA-1: debug and the
     v1.0.3+ release keystore. One may already exist for Drive. Reuse it.
3. In Supabase → Auth → Providers → Google, list the client ids with the web
   one first. Don't enable "skip nonce check", which is only for iOS.
4. In Supabase → Auth → Email, keep magic link/OTP on, and make the template
   body contain `{{ .Token }}`. Set up custom SMTP (for example Resend) before
   the public release, because the built-in SMTP is only meant for development.
5. Run with `flutter run --dart-define-from-file=env/dev.json`. Add `env/` to
   `.gitignore`, and commit an `env/example.json`.

## Edge cases

- **A Google account with no Drive scope granted.** Group sign-in still works.
  Backup asks for the scope the first time you use it.
- **Changing Google accounts.** If backup is linked to account A and you sign in
  to Groups with account B, allow it, and show both on the Settings tile. Don't
  silently swap the backup account.
- **Network down while signing in.** Show the error inline in the sheet, and
  keep the form state.
- **Session expiry.** `supabase_flutter` refreshes the session itself, and a
  failed refresh shows up as `signedOut` on the stream. The Groups tab then
  shows its signed-out state, and the cached data stays visible but read-only.

## Tests

- Unit test: `AccountRepo` against a fake `GoTrueClient` (the state machine for
  sending and verifying the code).
- Widget test: the sign-in sheet's code boxes (paste fills all six, backspace
  moves left, verify is disabled until 6 digits).
- Smoke test: `test/widget_test.dart` with no defines still reaches onboarding.
  Supabase is not initialized there and nothing crashes.

## Exit criteria

- [ ] On a real device with the release keystore: Google sign-in → a Supabase
      session exists → the `profiles` row is present.
- [ ] Email OTP works end to end with the real template.
- [ ] Drive backup: a fresh connect, then backup now, then restore, all still
      work on v7, both with **and** without a Supabase session.
- [ ] Auto-backup still triggers from all four `home_shell.dart` hooks.
- [ ] `SETUP.md` is updated, and a second person could follow it.
