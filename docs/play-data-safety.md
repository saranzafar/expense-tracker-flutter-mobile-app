# Play Console — Data safety answers (v2.1.0)

Answers for Play Console → App content → Data safety. They match
[privacy-policy.md](privacy-policy.md). Re-check against the form wording when
you fill it in; Google changes it.

## Fill-in checklist (copy question by question)

Play Console → App content → Data safety. Tick exactly what is below.

### Section 1: Data collection and security

- [ ] Does your app collect or share any of the required user data types? **Yes**
- [ ] Is all of the user data collected by your app encrypted in transit? **Yes** (HTTPS to Supabase and Google)
- [ ] How do you provide for users to request that their data is deleted? **Users can request that data be deleted** (in-app: Settings → Delete account). Web link: the hosted privacy policy URL, section "Deleting your data"
- [ ] Do you follow the Play Families Policy? **No**
- [ ] Independent security review? **No**

### Section 2: Data types (tick only these, leave everything else unticked)

For each one: Collected **Yes**, Shared **No**, Processed ephemerally **No**, Collection is **optional** (users can choose), Purposes as listed.

- [ ] Personal info → **Email address**: collected, not shared, optional, purposes: App functionality, Account management
- [ ] Personal info → **Name**: collected, not shared, optional, purposes: App functionality, Account management
- [ ] Personal info → **User IDs**: collected, not shared, optional, purposes: App functionality, Account management
- [ ] Financial info → **Other financial info** (group expenses and settlements): collected, not shared, optional, purpose: App functionality

- [ ] App info and performance → **Crash logs** and **Diagnostics**: collected, not shared, optional (Settings → Send error reports, default on), purpose: Analytics is NOT ticked, tick **App functionality** only. Not linked to identity (random install id, no account or email).
- [ ] Device or other IDs: **not** ticked. The install id is a random per-install value used only to group reports, not an advertising or device id.

Leave unticked: Location, Contacts, Photos and videos, Files and docs, Audio, Health and fitness, Messages, Web browsing, App activity, Device or other IDs, Calendar, Financial info → Purchase history / Credit score / User payment info.

### Section 3: Things that look like data collection but are not

- [ ] **Reminders and loan alerts (2.1):** local notifications scheduled on the device by `flutter_local_notifications`. No server, no push, no Firebase. Nothing leaves the device. Not collected.
- [ ] **Home-screen widgets (2.1):** native widgets fed from the on-device database via `home_widget`. Nothing leaves the device. Not collected.
- [ ] **POST_NOTIFICATIONS and RECEIVE_BOOT_COMPLETED** are permissions, not data collection. POST_NOTIFICATIONS is asked at runtime, only when the user turns a reminder on. RECEIVE_BOOT_COMPLETED re-arms scheduled reminders after reboot. No exact-alarm permission is declared (reminders are inexact).
- [ ] **CAMERA** (optional hardware): scans group invite QR codes on-device. No image stored or sent. Not collected.
- [ ] **Google Drive backup (optional):** goes to the user's own Drive app-data folder, not to the developer. Not collected. Drive's own consent screen covers it.
- [ ] **Backup file export, report PDFs, statements, Share:** user-initiated, sent only where the user picks. System file picker, so no storage permission. Not collected.
- [ ] **Recycle bin (30 days):** on device (and in the user's own backup). Not collected.
- [ ] **Remembered accounts** (id, email, name, method, refresh token): kept on device in Android Keystore-backed secure storage, excluded from Drive backup. Not a new data type.
- [ ] **Error reports (2.1):** our own insert-only Supabase table, no third-party crash SDK. Declared above as Crash logs and Diagnostics.
- [ ] **No analytics, ads, tracking or third-party crash reporting SDKs.** Nothing is used for advertising or personalisation.

### Section 4: Account deletion (Play requirement)

- [ ] In-app path: **Settings → Delete account** (Settings is behind the avatar on Home; last section while signed in)
- [ ] Web link: hosted privacy policy URL, section "Deleting your data"
- [ ] Data deleted: email, display name, account id, profile. Group memberships become "Former member"; group expenses stay in the group history under that name. Local data on the phone is left alone.

### Section 5: Permissions declared in the manifest (for the permissions form)

| Permission | Why | Data collection? |
| --- | --- | --- |
| `CAMERA` (feature not required) | Scan group invite QR | No |
| `POST_NOTIFICATIONS` | Reminders and loan alerts, asked in context | No |
| `RECEIVE_BOOT_COMPLETED` | Re-arm reminders after reboot | No |

No location, contacts, storage, SMS, exact-alarm or advertising-ID permissions.

The merged 2.1 release APK (checked with `aapt dump permissions`) also carries normal permissions added by libraries, none of them data collection: `INTERNET` and `ACCESS_NETWORK_STATE` (Groups, sign-in, Drive), `VIBRATE` (haptics), `WAKE_LOCK` and `FOREGROUND_SERVICE` (androidx.work, used by the notifications plugin), `USE_BIOMETRIC` / `USE_FINGERPRINT` (added by `androidx.biometric`, a transitive dependency; the app's own code never asks for biometrics). None needs a Play declaration.

---

## Reference detail (what the answers are based on)

### Overview questions

| Question | Answer |
| --- | --- |
| Does the app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (HTTPS to Supabase and Google) |
| Do you provide a way for users to request that their data is deleted? | **Yes**: in-app, Settings → Delete account. Also provide the web link: the hosted privacy policy URL (it documents the process and a contact email) |

## Data types collected

Only data from **Groups / sign-in** and **error reports** is collected by the developer. Personal
records never leave the device, and Drive backup goes to the user's own Drive
(not to the developer), so it is not "collected" here.

| Category | Data type | Collected | Shared | Optional | Purpose |
| --- | --- | --- | --- | --- | --- |
| Personal info | Email address | Yes | No | Yes (only when signing in) | App functionality, Account management |
| Personal info | Name (display name) | Yes | No | Yes | App functionality, Account management |
| Personal info | User IDs (account id) | Yes | No | Yes | App functionality, Account management |
| Financial info | Other financial info (group expenses and settlements) | Yes | No | Yes (only when using Groups) | App functionality |

**Error reports (2.1)** are collected: errors and warnings with app version,
build, Android version, phone make and model and a random install id. The
message has emails, tokens and 4+ digit runs scrubbed. Entries live on the
phone for at most 7 days (deleted once sent), on the server for 90 days. Not
linked to identity, encrypted in transit, not shared, and the user can turn
them off in Settings. Declared as Crash logs and Diagnostics.

Everything else (location, contacts, photos, files, health, messages, web
history, app activity, device IDs): **not collected**.

**Remembered accounts are not "collected".** To let the user switch between
their own sign-ins, the app keeps each account's id, email, display name,
sign-in method and Supabase session (refresh) token on the device, encrypted
with flutter_secure_storage (Android Keystore). Play defines collection as data
transmitted off the device, and these values only go to our own sign-in server
when the user switches to that account, which is the same email / user id
already declared above. No new data type is added to the form.

**New in 2.1, none of it collected.** Deleted items stay in an on-device recycle bin for 30 days (and in the optional Drive backup until they expire or the bin is emptied). Reminders and loan alerts are local notifications with no server. Reports, statements and backup files are user-initiated file exports or shares, sent only where the user chooses. The app declares `POST_NOTIFICATIONS` (runtime) and `RECEIVE_BOOT_COMPLETED`, and no exact-alarm permission. File picking uses the system picker, so there is no storage permission. No new data type is added to the form.

Notes for the form:

- **Shared = No.** Other group members see group data, but that is the user
  sharing with people they chose inside the app, which Play does not count as
  sharing with third parties. The hosting provider and Google act as service
  providers on our behalf, also not counted as sharing.
- **Camera** permission is used on-device to scan group invite QR codes. No
  image is stored or sent. This is not a data-collection answer, but expect the
  permissions declaration to ask.
- **Data processing is ephemeral?** No for the account and group data (it is
  stored until deletion).
- No data is used for advertising, analytics or personalisation.

## Security practices

| Question | Answer |
| --- | --- |
| Data encrypted in transit | Yes |
| Session tokens stored on device | Encrypted at rest (Android Keystore via flutter_secure_storage), excluded from Drive backup |
| Users can request data deletion | Yes |
| Committed to the Play Families policy | No (not a children's app) |
| Independent security review | No |

## Account deletion section (Play requirement)

- In-app path: **Settings → Delete account** (Settings is behind the avatar
  on Home; the action is in the last section while signed in).
- Web link: the hosted privacy policy URL, section "Deleting your data".
- Data deleted: email, display name, account id, profile. Group memberships are
  anonymised to "Former member" so other members' balances stay correct. Group
  expenses remain in the group history under that name.
