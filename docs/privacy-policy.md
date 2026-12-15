# Privacy Policy — Xpense Tracker

_Last updated: 2026-12-12 · App version 2.1.0_

Xpense Tracker is an offline-first personal finance app. This page says what
leaves your device, when, and how to get it deleted.

## The short version

- Your records, loans and projects stay on your phone. They are never uploaded
  unless you turn on Drive backup, and then only to your own Google Drive.
- If you use **Groups**, the group data you create is stored on a server so the
  other members can see it.
- Items you delete are kept in an on-device recycle bin for 30 days.
- Reminders and widgets are made on your phone. Nothing about them is sent anywhere.
- The app sends **error reports** (errors and warnings, with the app version
  and phone model) so bugs can be fixed. You can turn this off in Settings.
- There is no analytics, advertising or tracking in the app.
- You can delete your account inside the app: **Settings → Delete account**.

## What stays on your device

Records (expenses, income, loans), categories, projects and payments, loan
instalments, settings and the cached copy of your groups live in a SQLite
database and preferences on your phone. The app works fully with no account and
no network. We do not receive this data.

**Recycle bin.** Items you delete (records, loans, projects, payments,
repayments, categories) are kept in an on-device recycle bin for 30 days, so you
can restore them. They can include counterparty names, amounts and notes. They
are removed when the 30 days pass or when you choose Empty bin. While they are in
the bin they are included in your optional Drive backup and in any backup file
you export.

**Reminders and widgets.** Xpense can show daily-reminder and loan-due
notifications and home-screen widgets. These are created on your phone from your
own data, and nothing about them is sent anywhere. Android asks for notification
permission only when you turn a reminder on. A loan notification can show a
person's name on the lock screen.

**Sharing and export.** Reports (PDF), statements (image or text) and backup
files are created on your phone and leave it only when you pick an app in the
Android share sheet or choose where to save. Backup files are not encrypted and
contain your whole ledger, group member names and queued group changes, so share
them only with people and places you trust.

If you sign in, the app remembers each account you have signed in with on this
phone so you can switch between them. For each one it keeps the account id,
email address, display name, sign-in method (Google or email) and a session
token. These are stored only on the phone, in Android's encrypted secure
storage (keys held by the Android Keystore). They are not included in the Drive
backup and are never sent anywhere except to our sign-in server when you switch
to that account. Signing out of an account removes it from the phone; you can
also remove a signed-out account by long-pressing it in Settings → Accounts.

## Google Drive backup (optional)

If you connect Drive backup, the app uploads its backup files
(`xpense-backup.json`, the previous copy `xpense-backup.prev.json`, and a
legacy `xpense-backup.sqlite` for older app versions) to the **app data folder** of your own Google Drive. That folder is private to
this app and invisible in the Drive interface. The backup contains your records
and settings. It goes to your Google account, not to us. Drive backup is optional and may be offered while you sign in with Google;
the app remembers on the device the email address of the Google account Drive
runs as, and does not send it anywhere. You can disconnect at
any time under Settings → Backup. Delete the backup from your Google account
settings (Manage third-party apps) if you want it gone.

## Account and Groups (optional)

Signing in is only needed for Groups. You sign in with Google or with a 6-digit
code sent to your email. Signing in with Google can offer to turn on Drive backup at the same time; it is a separate, optional box.

When you use Groups, this is stored on our server (a Supabase project hosted in
**Singapore (ap-southeast-1)**):

| Data | Why |
| --- | --- |
| Email address | Sign-in |
| Display name | Shown to other members of your groups |
| Account identifier | Linking you to your memberships |
| Group names, currency and member list (including placeholder members you add by name) | Running the group |
| Group expenses (amount, description, category name, date, who paid, how it was split) | Computing balances for the group |
| Settlements between members | Computing balances for the group |

The camera, if you allow it, is used only to scan a group invite QR code. Nothing is recorded or sent.

Only members of a group can read that group's data. Your personal records are
**not** uploaded; a group expense creates a record on your device for your own
share only.

Data is used only to provide Groups. It is not sold, not shared with third
parties for their own use, and not used for advertising. Our hosting provider
(Supabase) and, for sign-in, Google process it on our behalf. Email codes are
sent through Resend, which delivers the message and does not keep your data
for any other purpose.

## Deleting your data

Open **Settings → Delete account** (the last section while you are signed in).
This:

- removes your profile and your sign-in from the server;
- turns your membership in each group into "Former member" so the other
  members' balances stay correct. Your name and account link are removed;
- leaves everything on your phone untouched, including cached groups, which
  stay readable offline but no longer sync.

Group expenses you entered remain in the group history, attributed to "Former
member", because other members' balances depend on them. To have specific
expenses removed, delete them in the group before deleting your account.

If you cannot open the app, contact the developer through
[github.com/saranzafar](https://github.com/saranzafar), giving the email address on
the account, and we will delete it.

Drive backups and local data are yours to delete: remove the backup from your
Google account, and clear app data or uninstall to wipe the phone copy.

## Error reports (optional)

When the app hits an error or a warning, it writes a short entry to a file on
your phone and sends it to our server when you are online. An entry holds the
time, the app version and build, the Android version, the phone make and model,
a random install id (not linked to your account, email or name), the message and
a stack trace. Before it is stored, emails, long tokens and every run of four or
more digits (amounts, phone numbers) in the message are replaced with
placeholders. Records, names and amounts are never attached.

An entry is deleted from your phone as soon as it is sent, and in any case after
7 days. On the server, reports are kept for 90 days and then deleted. They are
sent over HTTPS, are not used for advertising or analytics, and cannot be read
back by the app. Turn them off in **Settings → About → Send error reports**: nothing is
sent afterwards and the file on your phone is deleted.

## Retention

Server data is kept while your account exists and removed or anonymised when you
delete it. Server logs kept by our hosting provider are retained for a short
period for security and debugging.

## Children

The app is not directed at children under 13.

## Changes

Changes to this policy are listed here with a new "last updated" date.

## Contact

Through the developer's GitHub profile,
[github.com/saranzafar](https://github.com/saranzafar), or by opening an issue on
[the project repository](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/issues).
