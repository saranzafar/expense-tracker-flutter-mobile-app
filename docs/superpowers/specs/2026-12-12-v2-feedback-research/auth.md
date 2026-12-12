# Group A: identity / sign-in research

Repo: /Users/saran/playground/personal/flutter/expense-tracker-flutter-mobile-app (read-only; nothing modified).
Installed versions (pubspec.lock): google_sign_in 7.2.0, google_sign_in_android 7.2.18, supabase_flutter 2.18.3, gotrue 2.27.3, flutter_secure_storage 10.3.4, googleapis 13.2.0. The lock last changed 2026-12-05, before the v2.0.0 tag (2026-12-06), so shipped = these (strong hypothesis; I did not diff the tagged lock line by line).

## 1. Feedback items covered
1. Two sign-ins (Supabase for Groups, Google for Drive). Owner wants one that unlocks both.
2. After any Google sign-in, reopening the app asks to sign in again.
3. Google sign-in for Groups: no account chooser seen, tapping an account crashed the app, reopening required sign-in again.
4. "Whenever he opens, always Google login happens."

## 2. Root cause in THIS codebase

**Item 4 (prompt on every launch): Confirmed.**
- lib/features/backup/data/google_auth.dart:146-153 and :156-163. When `backupPrefs.enabled`, `GoogleAuthNotifier.build()` calls `silent()`, which calls `attemptLightweightAuthentication()` (:78) on every cold start.
- google_sign_in_android 7.2.18, lib/google_sign_in_android.dart:47-77. On Android that call is not silent. It first tries Credential Manager with filterToAuthorized+autoSelect. If that returns nothing, it **falls through to a second call with filterToAuthorized=false, autoSelect=false**. That second call shows the Google account bottom sheet. So any launch where the quiet path yields no credential pops the chooser. Multiple Google accounts on the phone also defeat auto-select (see Presence PR below).
- The v1.x code used v6 `signInSilently()`, which really was silent. The v7 rewrite (commit e6bc342) kept the same pattern, but the behaviour changed underneath it. CLAUDE.md and the doc comment ("Never prompts", google_auth.dart:74) are wrong for Android.

**Item 2 (login doesn't persist): Confirmed for Drive/Google, unproven for Supabase.**
- Confirmed: the Google side has no persisted state. `googleAuthProvider` starts null every launch (google_auth.dart:153). "Signed in" returns only if the fragile restore above succeeds. On Android 14 it may do nothing at all (flutter/flutter#174681), so the Backup page shows "connect" again. Background Drive calls then throw `DriveAuthRequired` (:183-185).
- Confirmed: signing in for Groups never touches `googleAuthProvider` (account_repo.dart:94-115 only calls `_google.signIn()` then `signInWithIdToken`; the GoogleSignInAccount is dropped). So a user who "signed in with Google" in onboarding/Groups sees Drive as not connected. That reads as "login not remembered".
- The Supabase session should persist. `Supabase.initialize` (main.dart:37) uses default SharedPreferences storage, and nothing in lib calls `signOut` except user actions (grep: settings_page.dart, account_tile.dart). Remembered refresh tokens are in secure storage (accounts_repo.dart:19-33). I found no code path that drops the session at launch. I cannot rule out a device-specific storage problem without logcat. Label: strong hypothesis that the Groups session persists and the complaint is mostly the Drive side.
- Guess (needs repro): if a user really lost the Groups session, candidates are gotrue "session removed when resumed without network" (supabase-flutter#716, old, likely fixed in 2.27.3) or a refresh-token rejection marking the account `needsReauth` (accounts_repo.dart, "Sign in again").

**Item 3 (no chooser, crash on picking account): Not reproducible by reading. No confirmed cause.**
- Native crashes in the Credential Manager callback cannot be caught from Dart. Known candidate: flutter/flutter#193432, an NPE in `PlatformGoogleIdTokenCredential.<init>` when googleid returns a null email (seen in release+R8 on Android 16). Installed 7.2.18 contains `googleIdTokenCredential.email ?: ""` (GoogleSignInPlugin.kt), so that is **fixed in what we ship**. It would only apply if a user ran an older build or an older plugin.
- Candidate: Android 14 "picker never renders, HiddenActivity only" (flutter/flutter#187395, versions 7.2.11-7.2.13; one report says fine on 7.2.17). We are on 7.2.18, so likely mitigated. Strong hypothesis, not confirmed.
- R8 check: I read build/app/outputs/mapping/release/configuration.txt from the local release build (Dec 6). androidx.credentials (credentials-1.6.0, credentials-play-services-auth-1.6.0, googleid-1.2.0) all ship consumer keep rules, and the manifest metadata holders are kept. proguard-rules.pro keeps com.google.android.gms.**. flutter_secure_storage 10 has no Tink dependency to strip. So R8 is **unlikely** the crash cause (strong hypothesis). One real R8 trap was #188363 (default_web_client_id stripped by resource shrinker), but we pass `serverClientId` explicitly via dart-define, and 7.2.16+ keeps the resource anyway.
- "No chooser seen" is plausible, not confirmed: authenticate() uses GetSignInWithGoogleOption (button flow), which should always show the sheet. A user who saw nothing may have hit #187395, or seen only the Android 15 "signing in as X" popup from the lightweight path.
- Config failure is not a crash: `clientConfigurationError` maps to a readable message (google_auth.dart:113). Wrong SHA-1/Play re-signing would show that, not crash. (SETUP.md says a Play App Signing SHA is a third client. The README distributes APKs, so this likely does not apply.)
- Action: get the crashing user's `adb logcat` / Android vitals stack trace before spending effort. Without it any fix is a guess.

**Why there are two sign-ins: Confirmed by design.** google_auth.dart:28-36 and docs/decisions.md (2026-11-08: "Sign-in only unlocks Groups", Drive separate, "One google_sign_in v7 integration serves both"). The integration is shared, the state is not.

## 3. How other apps handled the same complaint
(Only sources I opened; no Reddit/Play Store reviews found by search.)
- flutter/flutter#172066 "attemptLightweightAuthentication() always shows account selection": maintainer said "Whether that call shows UI is not under the control of the plugin" and 7.x has "no silent login option". Closed not planned. https://github.com/flutter/flutter/issues/172066
- flutter/flutter#174681 (dup): Android 15+ shows a sign-in popup, Android 14 does nothing. https://github.com/flutter/flutter/issues/174681
- Zierch/expense_tracker PR #3, another Flutter expense app, same bug: "that call is not a silent question." Fix: persist a local "has signed in" flag and only call lightweight auth when a session could exist; clear the flag when the SDK reports nothing. https://github.com/Zierch/expense_tracker/pull/3
- prodbytes/presence PR #199: chooser on restart when two accounts have authorized the app ("Credential Manager only auto-selects with exactly one"). Fix: store the account email, restore via Play services `GoogleSignInClient.silentSignIn()` with that account name, fall back to Credential Manager. https://github.com/prodbytes/presence/pull/199
- DEV Community, "Why My Flutter App Was Spamming Google Sign-In Prompts": cache the account in memory, restore only for users who linked Google, persist tokens. https://dev.to/rocisapps/why-my-flutter-app-was-spamming-google-sign-in-prompts-and-how-i-fixed-it-496h
- #193432 (NPE after account pick, release+R8; fixed by Kotlin conversion in flutter/packages#13005): https://github.com/flutter/flutter/issues/193432
- #187395 (Android 14 picker never shows; pin google_sign_in_android 7.2.10 or upgrade): https://github.com/flutter/flutter/issues/187395
- #173924: authorizationForScopes can return a stale token after the user revokes the app; Drive then 401s. https://github.com/flutter/flutter/issues/173924
- Supabase docs for native Google: ID token to `signInWithIdToken`; google_sign_in 7 nonce guidance is community-written (rulecms.com), so check against the docs before relying on it. https://supabase.com/docs/reference/dart/auth-signinwithidtoken
- I did not find a published open-source Flutter app that does exactly "Supabase session + Drive appData via one Google identity". The pattern below is assembled from the v7 API docs and the apps above.

## 4. Recommended solution
Principle: **the Supabase session is the app's only persisted identity. Google is a one-time grant, never a thing we re-authenticate at launch.**

1. **Stop calling `attemptLightweightAuthentication` at launch.** Delete `GoogleAuthNotifier._silent()`. This alone fixes item 4.
2. **Persist the link, not the session.** Add `googleEmail` (nullable) and keep `enabled` in `BackupPrefs` (backup_prefs.dart, SharedPreferences; CLAUDE.md rule: repo + notifier + main.dart override). `enabled && googleEmail != null` = Drive connected.
3. **Drive headers without an account object.** At backup time call the instance-level `GoogleSignIn.instance.authorizationClient.authorizationForScopes(driveScopes)`. It returns an access token without UI once the user has consented. Play Services' AuthorizationClient does the work, not Credential Manager, so no chooser. No refresh token or Edge Function is needed. Tokens last about 1h and are re-fetched per backup. On null, set a "reconnect Drive" state (existing `DriveAuthRequired` path) instead of prompting from the background.
   - Spike required (Guess until tested on device): the account-less client may pick or ask for the wrong account on a multi-account phone. If so, keep the `GoogleSignInAccount` from the interactive sign-in in memory and, after a cold start, use the Presence approach (Play services `silentSignIn` with `setAccountName(email)`) or accept one tap on "Reconnect".
4. **One sign-in flow.** In `AccountRepo.signInWithGoogle` (account_repo.dart:94): after `authenticate()`, in the same gesture call `authorizeScopes(driveScopes)` (consent shown as a second sheet), then `signInWithIdToken`. On success set `backupPrefs.enabled=true`, `googleEmail`, and `googleAuthProvider.state`. Make it a checkbox/second step in sign_in_sheet.dart and onboarding_page.dart: "Also back up to Google Drive". Skippable, so offline-first and "neither turns the other on silently" still hold: the user opts in, once, in one place.
5. **Backup page when already signed in with Google:** the "Connect" button becomes a scope-only `authorizeScopes` for `googleEmail`, with no second account chooser. Email-code users have no Google identity, so Connect still runs `authenticate()` there. Show a note if the Google email differs from the Supabase email.
6. **Sign-out semantics.** Account sign-out should not disconnect Drive silently (backups of local data must keep working). Offer "Also disconnect Drive" in the confirm dialog. Update CLAUDE.md ("Neither ever turns the other on") and docs/decisions.md.
7. **Item 3 hardening (cheap).** Keep google_sign_in_android >= 7.2.18 (add a comment in pubspec). Make `_run` in sign_in_sheet.dart catch non-`AccountException` errors (a raw ClientException or PlatformException from `signInWithIdToken` currently escapes `_guard`). Add a diagnostics line to the error text (code + Android SDK). Ship only after getting the real stack trace.
8. Tests: fake `GoogleIdentity` (already injectable) for the new flow; extend `account_repo_test`, `settings_onboarding_search_test`; add a launch test asserting zero `attemptLightweightAuthentication` calls.

## 5. Solved when
- Cold start (kill, reopen, airplane mode on and off) with Drive connected: no Google UI appears, Backup page shows connected, and `autoBackupIfDue` succeeds.
- Phone with 2+ Google accounts: same result, no chooser at launch.
- Groups sign-in with Google (one accept) shows both "Groups unlocked" and "Drive connected" when the checkbox is ticked; unticked leaves Drive off.
- Reopen after Groups sign-in: still signed in, no prompt (Android 13, 14, 15; release APK, obfuscated).
- Pick an account in the chooser on a release build on Android 14 and 15 with no crash. Cancel returns cleanly.
- Revoking the app in the Google account page leads to a "Reconnect Drive" state, not a silent failure or a crash.
- A grep test fails the build if `attemptLightweightAuthentication` reappears outside an explicit user action.

## 6. Work split
**MANUAL (owner):**
- Provide the crash stack trace (adb logcat / Play vitals) and device models, Android versions, number of Google accounts for items 3 and 4.
- Test on real Android 13/14/15 devices, one with 2+ Google accounts (emulators don't reproduce Credential Manager variants reliably).
- Decide: does Groups sign-out also disconnect Drive; is "also back up to Drive" a default-off checkbox.
- Google Cloud: confirm the OAuth consent screen lists the Drive appdata scope and is "In production" (Testing mode expires consent tokens after 7 days. That would also produce "login doesn't persist" for Drive; strong hypothesis worth checking first, takes 2 minutes).
- Supabase dashboard: confirm the web client id is in Authorized Client IDs; check the refresh-token/session-timebox settings are not set to a short lifetime.

**AUTONOMOUS (Claude):** items 1-8 in section 4, tests, CHANGELOG, CLAUDE.md / decisions.md / privacy docs updates, device spike code behind a debug screen.

## 7. Effort and risks
Effort: **M** (L if the account-less authorization spike fails and the Play services `silentSignIn` path is needed; that adds a direct `play-services-auth` Android dependency and a small platform channel).

Risks:
- Android's Credential Manager cannot be made guaranteed-silent (maintainer says so). The design avoids calling it at launch rather than fixing it.
- Migration: existing users who enabled backup have `enabled=true` and no `googleEmail`. After the update they see "Reconnect" once, one tap (the same one-time cost Zierch's PR notes).
- Stale-token 401s (#173924): handle by clearing the token and re-authorizing.
- Combining authn+authz in one gesture shows two sheets on Android (identity, then Drive consent). It is "one sign-in" for the user but not one dialog. Say so in the UI.

Pushbacks:
- I would not add a server-side refresh token (auth-code exchange + Edge Function). It is more attack surface, and per-backup `authorizationForScopes` is enough for a user-triggered/foreground backup app.
- I would not claim a fix for item 3 yet. No cause is confirmed; R8 and the null-email NPE are both ruled out for the shipped build as far as I can read.
- Do not "fix" item 2 by lengthening Supabase sessions. The evidence points to the Google/Drive side.
