# Play Console — Data safety answers (v2.1.0)

Answers for Play Console → App content → Data safety. They match
[privacy-policy.md](privacy-policy.md). Re-check against the form wording when
you fill it in; Google changes it.

## Overview questions

| Question | Answer |
| --- | --- |
| Does the app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (HTTPS to Supabase and Google) |
| Do you provide a way for users to request that their data is deleted? | **Yes**: in-app, Settings → Delete account. Also provide the web link: the hosted privacy policy URL (it documents the process and a contact email) |

## Data types collected

Only data from **Groups / sign-in** is collected by the developer. Personal
records never leave the device, and Drive backup goes to the user's own Drive
(not to the developer), so it is not "collected" here.

| Category | Data type | Collected | Shared | Optional | Purpose |
| --- | --- | --- | --- | --- | --- |
| Personal info | Email address | Yes | No | Yes (only when signing in) | App functionality, Account management |
| Personal info | Name (display name) | Yes | No | Yes | App functionality, Account management |
| Personal info | User IDs (account id) | Yes | No | Yes | App functionality, Account management |
| Financial info | Other financial info (group expenses and settlements) | Yes | No | Yes (only when using Groups) | App functionality |

Everything else (location, contacts, photos, files, health, messages, web
history, app activity, device IDs, crash logs, diagnostics): **not collected**.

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
