# Setup — Xpense Tracker

The app runs **fully offline** out of the box. The setup below is for two *optional* features: Google Drive backup (§ 2) and the account behind Groups (§ 5). Skip what you don't need. Release builds are covered in § 3 and § 6.

## 1. Get the project running

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # only if drift schema changes
flutter run                                                # plug in an Android device
```

Requires the Flutter SDK with Dart `^3.11.5`. Android is the only maintained
platform — the other platform folders are stock `flutter create` scaffolding.

Sanity checks before you commit:

```bash
flutter analyze
flutter test
```

## 2. (Optional) Enable Google Drive backup

Backups land in a **hidden app-data folder** on the signed-in user's Drive — invisible in their Drive UI, scoped to this app only. To make sign-in work on your device, you need an OAuth 2.0 client ID in Google Cloud Console.

### a) Get your debug SHA-1

```bash
cd android
./gradlew signingReport
```

Look for the block under `Variant: debug`. Copy the **SHA-1** line.

(For release builds later, generate a release keystore and grab its SHA-1 the same way.)

### b) Create a Google Cloud project

1. <https://console.cloud.google.com> → top bar → **New project** (or reuse one).
2. **APIs & Services** → **Library** → search **Google Drive API** → **Enable**.
3. **APIs & Services** → **OAuth consent screen**:
   - User type: **External**
   - App name: `Xpense Tracker` (or your own)
   - Support email: yours
   - Scopes: add `.../auth/userinfo.email` and `.../auth/drive.appdata`
   - Test users: add your own Google account
4. **APIs & Services** → **Credentials** → **Create credentials** → **OAuth client ID**:
   - Type: **Android**
   - Package name: the `applicationId` from `android/app/build.gradle.kts` (default: `com.example.xpense_traker`)
   - SHA-1: paste from step (a)

No `google-services.json` is needed — that's for Firebase. `google_sign_in` 7.x matches via package name + SHA-1 at runtime (and needs `GOOGLE_SERVER_CLIENT_ID` on Android, see § 5b).

### c) Try it out

1. `flutter run` → Settings → **Backup** → **Connect Google**
2. Sign in with the test-user account you added in step (b).
3. Tap **Back up now** → "Backup uploaded ✓".
4. To see your backup file metadata, visit <https://myaccount.google.com/permissions> — this app should appear with "View and manage its own configuration data in your Google Drive". (You won't see the file in the normal Drive UI; that's by design.)

### Troubleshooting

- **"Sign-in not configured (error 10)"** — `DEVELOPER_ERROR`. Google matches the app by
  `(package name + SHA-1 of the signing key)` and found no OAuth client for that pair. Either the
  fingerprint was never registered, or **the signing key changed** — a new machine has a new debug
  keystore, and a regenerated release keystore has a new fingerprint too. Fix it in the Console, not
  in the code: see [§ 4](#4-changing-machines-or-rotating-the-signing-key).
- **There is no client ID in this codebase, and that's correct.** `GoogleSignIn` is constructed with
  scopes only (`google_auth.dart`), there's no `google-services.json`, and Android OAuth clients are
  never referenced by ID at runtime. Pasting a client ID into the app fixes nothing.
- **"Sign in failed" / silent fail**: 90% of the time this is the SHA-1 mismatch. Re-run `./gradlew signingReport`, paste the *exact* SHA-1 (uppercase, with colons), wait a couple of minutes for Google to propagate.
- **"This app is blocked"**: your test account isn't in the consent-screen test-users list. Add it.
- **"403 storageQuotaExceeded"**: the user's Drive is full. We surface this in the Backup screen.
- **Nothing changed after editing an OAuth client** — propagation takes 5 minutes to a few hours
  (Google says so on the client page). Retrying immediately still returns error 10 and looks like
  the edit failed. Also confirm the edit actually *saved*: the toast reads **"OAuth client saved"**,
  which is not the same as **"Client ID copied to clipboard"**.

### "This app isn't verified" on the login screen

This is **not** about your APK signing or "unknown sources" — it's Google's **OAuth consent-screen warning**. It appears because the consent screen is in **Testing** mode (or unverified Production) *and* the app requests a **sensitive scope** (`drive.appdata`). Google requires a formal verification review before showing that consent to the public without a warning.

**To get past it (you / your test users):**
1. On the warning, tap **Advanced** (bottom-left).
2. Tap **"Go to Xpense Tracker (unsafe)"** → continue → grant access.

This works as long as the account is listed under **OAuth consent screen → Test users** (up to 100). For personal use or a handful of users, this is the normal, correct path — **no verification needed**.

**To remove the warning entirely (public release):** OAuth consent screen → **Publish app** (Production) → complete **verification** (privacy policy URL, app/domain ownership, scope justification). Can take days to weeks.

> ⚠️ **7-day token expiry in Testing mode.** While the consent screen is in *Testing*, Google expires refresh tokens after **7 days** for sensitive scopes. This means silent sign-in (used by auto-backup) stops working roughly weekly and the user must reconnect under Settings → Backup. For reliable long-term auto-backup, publish to **Production (verified)**.

---

## 3. Release builds

> **`flutter run` vs `flutter build apk`** — `flutter run [--release]` builds, installs, and *launches* the app on a connected device for testing; it does not give you a shareable `.apk`. To produce an installable APK file, use **`flutter build apk`** (see step **d** below). Outputs land in `build/app/outputs/flutter-apk/`.

Debug-signed APKs from `flutter run` are fine for development, but to publish or sideload to other devices you need a release keystore + a separate OAuth client.

### a) Generate a release keystore (one-time, NEVER lose this)

```bash
mkdir -p ~/keystores
keytool -genkeypair -v -keystore ~/keystores/xpense-release.jks \
  -keyalg RSA -keysize 4096 -validity 10950 -alias xpense
```

⚠ **Back up the `.jks` file and its passwords to a password manager + encrypted cloud storage —
somewhere that is not this laptop.** Losing it means every existing user must uninstall (destroying
their local database) before they can install your next version. That has already happened once to
this app; see [§ 4](#4-changing-machines-or-rotating-the-signing-key).

The keystore is **not** a build artifact. It, its passwords, and the fingerprints registered in
Google Cloud are the app's permanent identity — treat them like the domain name, not like
`build/`.

### b) Wire it into the build

Create `android/key.properties` (gitignored):

```properties
storePassword=YOUR_PASSWORD
keyPassword=YOUR_PASSWORD
keyAlias=xpense
storeFile=/absolute/path/to/xpense-release.jks
```

The `android/app/build.gradle.kts` in this repo already loads `key.properties` if present, enables R8 + resource shrinking, and signs the `release` build type with it. If the file is missing, it falls back to debug signing so CI / fresh clones still build.

### c) Register the release SHA-1 with Google Cloud

```bash
cd android && ./gradlew signingReport   # copy the "Variant: release" SHA-1
```

In Google Cloud Console → **APIs & Services → Credentials** → **+ Create credentials → OAuth client ID**:
- Type: **Android**
- Name: `Xpense Tracker Android (release)`
- Package name: `com.example.xpense_traker`
- SHA-1: the release fingerprint you just copied

You'll end up with **two** OAuth clients (debug + release) sharing the same package name. That's correct — Google Sign-In matches by `(package + SHA-1)` at runtime and routes each build to the right client.

Wait ~5 minutes after saving for propagation.

### d) Build

```bash
flutter clean && flutter pub get
tool/build_release.sh            # reads env/prod.json; see § 5e and § 6
```

The script refuses to build when `env/prod.json` (or the path you pass) is missing or has an empty
`SUPABASE_URL`, `SUPABASE_ANON_KEY` or `GOOGLE_SERVER_CLIENT_ID`, then runs
`flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols/<version>
--dart-define-from-file=<file>`, with `<version>` read from `pubspec.yaml`. Use it instead of typing
the command: a release built without the defines compiles fine and silently hides Groups.

Outputs three APKs in `build/app/outputs/flutter-apk/`. Ship `app-arm64-v8a-release.apk` to ~95 % of users.

> **Never ship a universal APK.** `--split-per-abi` adds an offset to the version code
> (armeabi-v7a +1000, arm64 +2000, x86_64 +4000), so v1.0.5's arm64 APK is versionCode 2006 and
> v2.0.0's is 2008. A universal `flutter build apk` of 2.0.0 would be versionCode 8, which Android
> treats as a downgrade and refuses to install over 2006: users would have to uninstall and lose
> their data. Always release through `tool/build_release.sh`.

To prove an update keeps data before publishing: install the previous release's APK from GitHub
on an emulator, add a few records, then `adb install -r` the new APK and check they are still
there.

For Play Store, use `flutter build appbundle --release ...` instead. Play re-signs the bundle with its own "App Signing" key — you'll need to register **that** SHA-1 (visible in Play Console → App integrity, after the first upload) as a **third** OAuth client.

### e) Always archive

Each release: keep the matching `build/symbols/<version>` folder, the APK files, and a note of the git commit hash. Without the symbols, obfuscated crash reports from that build can never be decoded.

---

## 4. Changing machines, or rotating the signing key

Both signing keys live outside the repo, so a fresh laptop has **neither**. Sign-in then fails with
error 10 on every build until the new fingerprints are registered. This section is the recovery
playbook — it has already been needed once.

### a) Work out which key signs the build you're testing

| Build | Signed with | Fingerprint from |
| --- | --- | --- |
| `flutter run` / `flutter build apk --debug` | `~/.android/debug.keystore` (auto-created per machine) | `Variant: debug` |
| `flutter build apk --release` with `android/key.properties` present | your release keystore | `Variant: release` |
| `flutter build apk --release` **without** `key.properties` | falls back to the *debug* key — see `build.gradle.kts` | `Variant: debug` |

That last row is the quiet one: a "release" APK can be debug-signed, and then only the debug
fingerprint will let it sign in.

```bash
cd android && ./gradlew signingReport      # both variants, SHA-1 and SHA-256
```

To check what actually signed an APK you already built or downloaded:

```bash
$ANDROID_HOME/build-tools/<ver>/apksigner verify --print-certs app-arm64-v8a-release.apk
```

### b) If you still have the release keystore

Copy the `.jks` across, recreate `android/key.properties` pointing at it (see § 3b), and register
the **new machine's debug** SHA-1. The release fingerprint is unchanged, so existing installs keep
updating normally. Nothing else to do.

### c) If the release keystore is gone

It cannot be recovered or recreated — the fingerprint is derived from a private key that no longer
exists. Generate a new one (§ 3a) and accept the consequences:

- **Every existing install must be uninstalled** before the new build will install. Android refuses
  an APK whose certificate differs from the installed one, and there is no override.
- **Uninstalling wipes the local database.** Tell users to back up to Drive *first*, in the old
  version, while its sign-in still works — which means fixing the OAuth fingerprint before you ship,
  not after.
- Bump `version:` in `pubspec.yaml` as usual; the version code is unrelated to signing.

### d) Update the OAuth clients

Google Cloud Console → **APIs & Services → Credentials**. There is one Android client per
`(package name, SHA-1)` pair, and the fingerprint field is editable.

**Edit the existing clients rather than creating new ones.** When a key is gone for good there is
nothing to preserve, and replacing keeps the list at two working clients instead of four with two
dead ones. Creating a second client is only right when both keys are still in use.

| Client | Set its SHA-1 to |
| --- | --- |
| `Xpense Tracker Android (release)` | `Variant: release` fingerprint of your release keystore |
| `Xpense Tracker Android (debug)` | `Variant: debug` fingerprint from *this* machine |

Package name stays `com.example.xpense_traker` on both. Save — confirm the toast says **"OAuth
client saved"** — then wait 5+ minutes for propagation before retrying on the device.

### e) Checklist

```text
[ ] release keystore restored or regenerated, and backed up OFF this machine
[ ] android/key.properties recreated (gitignored — never commit it)
[ ] ./gradlew signingReport run; both SHA-1s copied
[ ] release OAuth client SHA-1 updated + saved
[ ] debug OAuth client SHA-1 updated + saved
[ ] your account still listed under OAuth consent screen → Test users
[ ] waited for propagation, then Connect Google succeeds on a real build
[ ] if the release key changed: release notes warn users to back up before uninstalling
```

## 5. Accounts (Supabase) and `--dart-define`

Accounts unlock **Groups** and nothing else. A build without the values below
still runs: Supabase is never initialised and the account row and Groups are
hidden. Drive backup (§ 2) is independent of this section: signing in here does
not enable backup, and connecting backup does not sign you in here.

### a) Create the hosted Supabase project and apply the schema

1. Create a project at supabase.com in a region near your users (note the region for the privacy
   policy).
2. Project Settings → API: copy the **Project URL** and the **anon / publishable key**. Never put
   the `service_role` key in the app or the repo.
3. Apply the migrations from this repo. This targets the hosted project, so run it on purpose:

   ```bash
   supabase login
   supabase link --project-ref <ref>
   supabase db push          # applies supabase/migrations/* in order
   ```

   Run `supabase test db` against the local stack first. Never run `supabase db reset` against
   anything but the local stack.
4. Deploy the account-deletion function (§ 5f):
   `supabase functions deploy delete-account`.

### b) Google OAuth clients (same Google Cloud project as § 2)

`google_sign_in` v7 (Credential Manager) needs:

1. A **Web application** OAuth client. Its client id is the `serverClientId`: it
   goes into `GOOGLE_SERVER_CLIENT_ID` below **and** into Supabase. Its client
   secret goes into Supabase too.
2. An **Android** OAuth client for **each** signing SHA-1, with package
   `com.example.xpense_traker`: one for the debug keystore and one for the
   release keystore (§ 3c, § 4). If § 2 already created them, reuse them.

Then in Supabase → Authentication → Providers → Google: enable it, and put the
client ids in **Authorized Client IDs** with the **web client first**, then the
Android ones (comma separated). Leave **Skip nonce check** off. It is only for iOS.

> v7 on Android refuses to start sign-in without a server client id. **Every
> build that uses Google sign-in, Drive backup included, must be run or built
> with `GOOGLE_SERVER_CLIENT_ID`**, or backup fails with "serverClientId must be
> provided on Android". Release builds are no exception.

### c) Email code (OTP)

The local stack picks the template up from `supabase/config.toml`, but a **hosted project does not
read it**. Set it by hand: Supabase → Authentication → Emails → **Magic Link** (and **Confirm
signup**), and paste the contents of `supabase/templates/otp_code.html` as the body. The body must
contain `{{ .Token }}` (the 6-digit code); the shipped template does. Set a subject too, for
example "Your Xpense Tracker code".

The app calls `signInWithOtp` then `verifyOTP`, so the email must show the code
and not only a link. Codes can be requested once per 60 seconds.

Supabase's built-in SMTP is for development only (a few emails an hour, only to
team members). **Set up custom SMTP before any public release**: Project
Settings → Authentication → SMTP Settings, for example with Resend, and verify
your sending domain.

Three hosted-project traps, all found while setting up v2.0.0:

- **On the free plan the email templates cannot be edited until custom SMTP is
  set.** Without it the email carries only a link, and the app has no way to use
  a link. Set SMTP first, then the template.
- **The hosted default code length is 8 digits.** The app's code field takes 6.
  Set Authentication → Providers → Email → OTP length (`mailer_otp_length`) to 6.
- **The default email rate limit is 2 an hour** for the whole project. Raise it
  under Authentication → Rate Limits once custom SMTP is on (v2.0.0 uses 30).

With Resend, the SMTP host is `smtp.resend.com`, port 465, user `resend`, and
the password is a Resend API key. Until a domain is verified in Resend, the
sender must be `onboarding@resend.dev`, and mail only reaches the Resend account
owner's own address. Resend's free plan allows 100 emails a day and 3,000 a month.

### d) Run with the values

Copy `env/example.json` to `env/dev.json` (everything in `env/` except the
example is gitignored) and fill it in:

```json
{
  "SUPABASE_URL": "https://abcd1234.supabase.co",
  "SUPABASE_ANON_KEY": "eyJ...",
  "GOOGLE_SERVER_CLIENT_ID": "1234-abcd.apps.googleusercontent.com"
}
```

```bash
flutter run --dart-define-from-file=env/dev.json
flutter build apk --release --split-per-abi --obfuscate \
  --split-debug-info=build/symbols/<version> --dart-define-from-file=env/prod.json
```

### e) Production values

Release builds read `env/prod.json`, shaped like `env/example.json` and pointing at the **hosted**
project, not the local stack. `tool/build_release.sh` checks it before building (§ 3d).

### f) Account deletion (Edge Function)

Play requires in-app account deletion. The app's **Delete account** button calls the
`delete-account` Edge Function (`supabase/functions/delete-account/index.ts`). It verifies the
caller's JWT, runs `delete_my_account()` as that user (anonymises their group memberships to
"Former member", removes the profile), then deletes the `auth.users` row with the service role.
That last step cannot be done from SQL or from the app.

```bash
supabase functions deploy delete-account     # the service role key is injected by the platform
```

`config.toml` keeps `[edge_runtime]` disabled so `supabase start` stays fast. To try the function
locally, set `enabled = true` there, run `supabase functions serve delete-account` and point a dev
build at the local stack. Without the function deployed, Delete account fails with "Could not
delete the account".

After deletion the app signs out locally and leaves everything on the phone alone. Cached groups
remain readable offline but no longer sync.

### g) Checklist

```text
[ ] Hosted project created; supabase db push applied; delete-account function deployed
[ ] Magic Link template set to supabase/templates/otp_code.html on the hosted project
[ ] Web OAuth client created; its id is serverClientId and is listed first in Supabase
[ ] Android OAuth client exists for the debug SHA-1 and for the release SHA-1
[ ] Custom SMTP configured before public release
[ ] Settings → Sync shows "Sign in"; Google and email code both create a session
[ ] Backup still connects, backs up and restores with AND without a Supabase session
```

## 6. Release checklist

```text
[ ] pubspec.yaml version bumped (name+build); CHANGELOG.md section written
[ ] env/prod.json filled in for the hosted project
[ ] Custom SMTP configured and the sending domain verified (§ 5c)
[ ] Google consent screen: app name, logo, support email set; published, not "Testing"
    (unverified Production is fine for GitHub-only releases: users tap through a one-time
    warning, capped at 100 users until verified)
[ ] flutter analyze clean, flutter test green, supabase test db green (local stack)
[ ] tool/build_release.sh   (signed with the release keystore, § 3)
[ ] Archive build/symbols/<version>, the APKs and the commit hash
[ ] Installs over the previous release on a real device
[ ] GitHub release: tag vX.Y.Z on main, attach the three APKs, notes from CHANGELOG.md

Only if publishing to Google Play:

[ ] Play Console: privacy policy URL (docs/privacy-policy.md hosted), Data safety form
    (docs/play-data-safety.md), account-deletion section
[ ] Internal-testing track with a few friends for a week; watch Supabase logs for
    RLS denials and RPC errors; then production
```
