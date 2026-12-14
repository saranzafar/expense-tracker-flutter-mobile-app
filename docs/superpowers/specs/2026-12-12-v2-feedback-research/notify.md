# Feedback group F: Alerts, reminders, widgets

## 1. Feedback items covered
1. No notification when a loan (given or taken) is due soon. User wants one every day.
2. "50 types of predefined notifications" reminding daily to add entries, with quick-add from the notification.
3. A home-screen widget so users skip opening the app for some tasks.
4. Owner question: is Firebase needed, or can this be local?

## 2. Root cause in THIS codebase
- **Confirmed (pubspec.yaml, whole file; grep of lib/ and pubspec.yaml):** there is no notification, alarm, workmanager, home_widget or Firebase dependency or code. The grep only hit unrelated "ScrollNotification" and share-sheet "reminders".
- **Confirmed (android/app/src/main/AndroidManifest.xml:2):** the only declared permission is CAMERA. No POST_NOTIFICATIONS, no RECEIVE_BOOT_COMPLETED, no receivers.
- **Confirmed (docs/decisions.md:42):** push notifications are listed as deliberately not built.
- **Confirmed (lib/features/groups/ui/group_widgets.dart:398-418, people/ui/person_page.dart:255):** the only "reminder" is a manual share-sheet message about a debt. The code comment says "Local only: there is no push backend."
- **Confirmed (lib/data/up_next.dart:36, 97):** the due-date logic already exists. `upNextProvider` ranks overdue loans and loans due within `kUpNextDueSoonDays = 14`, using `loan.expectedReturnAt` (database.dart:45) and `isOpen`. It only shows on Home while the app is open. So the feedback is a missing delivery channel, not missing data.
- **Confirmed (lib/main.dart:56, home_shell.dart:344):** persisted settings follow the repo + notifier + `main.dart` override pattern. The shell already has lifecycle hooks (resume/pause), a natural place to reschedule.
- **Confirmed (database.dart:1769-1773):** the DB is a `LazyDatabase` over `NativeDatabase.createInBackground` in the documents directory. A second isolate can open the same file.
- **Confirmed (android/app/build.gradle.kts:19,33-34):** minSdk/targetSdk/compileSdk come from Flutter defaults.
- **Strong hypothesis:** "every day" for loans means a daily nudge while loans are overdue or near due, not one ping at the due date. Users keep forgetting, so a single ping is what they were missing.
- **Guess:** "50 types" means 50 rotating message texts, not 50 categories. The reporter probably saw a competitor with many reminder presets.
- **Guess:** the widget is wanted mainly for quick-add, and secondarily for balance.

## 3. How popular apps handled it (sources)
- **Cashew** (open source) has a daily reminder at a chosen time with three modes: if app not opened that day, one day from last open, or every day. It schedules ahead, one id per day for 14 days. Source: L-Edgar issue #109, https://github.com/issaczerubbabela/L-Edgar/issues/109 (quoted: non-Everyday types "start tomorrow, so using the app counts and today's reminder doesn't come"; users like "If app not opened" because it "stays quiet on days they're already engaged"). I read this second-hand through another repo's issue, not Cashew's own tracker.
- **Duolingo** rotates copy with a bandit over templates and penalises recently shown ones. Eugene Yan's summary of their paper: "repeating the same template leads to familiarity and diminishing returns on engagement"; Duolingo reported DAU +0.5%, new-user retention +2%. https://eugeneyan.com/writing/push. Note this is server-side, per-user optimised, with a large user base. It does not transfer to a local app with no analytics.
- **Fatigue evidence.** Same source: Pinterest cut volume and saw CTR rise 11-31%, and "irrelevant or unwelcomed pushes risk having the user disable notifications, uninstall apps". Airship 2022 consumer research (via a secondary summary, not the primary report): too many messages is the top opt-out reason at 51%. https://www.airship.com/newsroom/urban-airships-mobile-app-retention-study-for-key-industry-verticals/ is the 2016 retention study, a different number. Treat the 51% as unverified.
- **Money Manager, Wallet, Spendee, Khatabook:** I found no primary source (Reddit thread, changelog or review) for how they implement or are criticised for reminders. A Reddit search returned nothing usable. I am not citing any. Listings show a single daily reminder at a user-chosen time is the norm. One blog recommends one daily reminder, droppable after a few weeks: https://cashflow.hamzawaleed.com/blog/smart-notifications (one author's opinion).
- **Android platform rules:**
  - Android docs: "Most apps can schedule tasks and events using inexact alarms. If your app's core functionality depends on a precisely-timed alarm... such as for an alarm clock app or a calendar app... it's OK to use an exact alarm." https://developer.android.com/develop/background-work/services/alarms
  - Android 14 denies SCHEDULE_EXACT_ALARM by default for new installs targeting 13+. https://developer.android.com/about/versions/14/behavior-changes-all (seen in search results, not fetched in full).
  - Play policy: USE_EXACT_ALARM is for alarm/timer and calendar apps; others are directed to SCHEDULE_EXACT_ALARM; non-qualifying declarations are rejected. Source: Play Console Help https://support.google.com/googleplay/android-developer/answer/9888170 (reported via search summary, I did not read the page text).
  - flutter_local_notifications README: USE_EXACT_ALARM "may face store review"; actions run on the main isolate only if `showsUserInterface` is set, else in a spawned background isolate ("this function runs in a separate isolate!"); RECEIVE_BOOT_COMPLETED + `ScheduledNotificationBootReceiver` reschedule after reboot. https://github.com/MaikuB/flutter_local_notifications/blob/master/flutter_local_notifications/README.md
  - Drift in a notification isolate: maintainer says the busy timeout makes lock conflicts unlikely, and suggests `shareAcrossIsolates` if the isolates share a group. https://github.com/simolus3/drift/discussions/3715

## 4. Recommended solution
**Firebase answer (item 4): not needed.** Daily reminders, loan-due alerts and widgets are all device-local. AlarmManager (via flutter_local_notifications) fires with no network and no account. This matches the app's offline-first rule and keeps the Play data-safety form unchanged. FCM would only be needed for server-originated events while the app is closed: a group member adds an expense, a settlement is recorded, or someone joins. That requires Firebase project + google-services.json + a Supabase Edge Function or DB webhook to send, device token storage, and updates to `docs/privacy-policy.md` and `docs/play-data-safety.md`. Defer it. Groups already sync on launch/resume.

**Packages (versions from pub.dev API, 2026-12-12):**
- flutter_local_notifications 23.0.4 (published 2026-11-23). Caveat: per its README it needs Flutter >= 3.44.0, AGP 9.1.1 and compileSdk 37 (and, per a changelog excerpt in search results, Dart 3.12). The repo has `sdk: ^3.11.5`. Either upgrade Flutter first or pin an older major. I did not determine which older version fits. This is the first thing to check.
- timezone 0.11.2 and flutter_timezone 5.1.1 (needed for `zonedSchedule`).
- home_widget 0.10.0 (2026-09-17). Widgets must be written natively; the package is the Dart bridge.
- Not needed: workmanager 0.10.10, android_alarm_manager_plus 5.1.2, Firebase.

**Scheduling design.**
- Use `zonedSchedule` with `AndroidScheduleMode.inexactAllowWhileIdle`. Do **not** declare SCHEDULE_EXACT_ALARM or USE_EXACT_ALARM. A "log your expenses" nudge does not need minute precision. A finance app is not an alarm/calendar app, so USE_EXACT_ALARM would likely be rejected (strong hypothesis, from the policy text; Google decides).
- Request POST_NOTIFICATIONS (Android 13+) in context, when the user turns reminders on in Settings, never at first launch. Add the permission and `RECEIVE_BOOT_COMPLETED` plus the plugin's boot receiver to the manifest.
- Cashew-style rolling window: after each app open/resume, cancel and re-schedule the next ~14 days of one-shot reminders. This is what lets "skip today if I already logged" work without a background task, because opening the app and logging simply cancels today's id. Avoid `matchDateTimeComponents` repeating, which cannot skip a day.
- Loan alerts: a pure function `loanAlertPlan(loans, now, prefs)` (like `up_next.dart`) returning (id, fireAt, title, body) for open loans with `expectedReturnAt`: 3 days before, on the day, then daily while overdue, capped (for example 7 overdue days, then weekly). Re-run on any loan change via the existing `dataChangeProvider`, and cancel on settle or delete. Notification text should avoid amounts when `balanceHidden` is on.
- Channels: two Android channels, "Daily reminder" and "Loans due", so users can mute one without losing the other.

**On "50 types".** Push back. Fifty notification types will drive opt-outs. Do 1 daily reminder (user-chosen time, off by default or opt-in in onboarding), 1 loan-due alert, and a pool of about 20-30 short rotating copy lines for the daily reminder, chosen deterministically (hash of date) so the same line never appears two days running. Cheap, offline, and captures the Duolingo "same template decays" finding without a server. Ship about 10 first. Add "skip if already logged today" and an optional end-of-week summary only if asked.

**Quick-add from the notification.**
- v1 (recommended): action buttons "Expense" and "Income" with `showsUserInterface: true`. The tap opens the app and runs `openRecordForm` with the type preselected (a one-shot provider like `activityFilterProvider`, consumed with `ref.watch`). No background isolate and no drift concurrency.
- v2 (optional): inline text reply via RemoteInput ("250 lunch") handled in `onDidReceiveBackgroundNotificationResponse`, which runs in a separate isolate. It must open its own `AppDatabase` and parse with `parseMoneyMinor`, with `@pragma('vm:entry-point')`. Per the drift discussion a second connection is workable but a write while the UI is open will not trigger the main isolate's stream until drift's cross-isolate update notification, so the UI can look stale (Guess, untested). It also bypasses the currency and category choices in the form. Only do this if v1 feels too slow.

**Widgets (home_widget 0.10.0).**
- Quick-add widget (recommended): two buttons (+ Expense, + Income) that deep-link into the add form. Needs only native XML/RemoteViews and an intent. Smallest, safest.
- Balance widget: optional. Privacy matters: a home screen is visible without unlocking. Write the displayed string from Dart via `HomeWidget.saveWidgetData`, show "Hidden" when `balanceHiddenProvider` is true, and default to hidden unless the user opts in. Must be updated on data change, with a debounce.
- Use XML layouts, not Glance. Glance adds Kotlin/Compose dependencies to a Flutter-only repo, with no benefit for two buttons.
- Colours must come from tokens: note `design_guard_test` scans only `lib/`, so native XML needs a manual light/dark palette check.

**Files to change/add.**
- pubspec.yaml; AndroidManifest.xml; new `android/.../res/layout` and widget provider XML plus a small Kotlin AppWidgetProvider.
- New `lib/features/notifications/{data,ui}/`: `notification_service.dart`, `reminder_plan.dart` (pure), `reminder_copy.dart`, settings section in `settings_page.dart`.
- Prefs in SharedPreferences via a new repo plus notifier plus `main.dart` override (three places per CLAUDE.md). **No drift schema change, schemaVersion stays 8.** Prefs: dailyEnabled, time, loanAlertsEnabled, leadDays.
- Hook the rescheduler into `home_shell.dart` resume, post-first-frame and `dataChangeProvider`. Initialise the plugin in `main()`.
- Docs: CHANGELOG, `docs/decisions.md` (remove push-notification line, record inexact-only choice), README. Privacy docs need only a line noting local notifications, nothing sent.
- Does a Settings change survive Drive restore? App settings ride in backup metadata; restored reminders must be re-scheduled on next launch (the reschedule on open covers it).

## 5. Solved when
- On Android 13+, enabling reminders triggers the permission prompt exactly once, in context. Denial leaves the toggle off with an explanation, no crash.
- With reminders on at 20:00, a notification arrives that day, and the next 14 days are scheduled (verify with `getPendingNotificationRequests`). A day where the user logged an entry before the time has no notification.
- Rebooting the device keeps the schedule. Force-stopping then opening the app restores it.
- An open loan due in 3 days produces alerts at -3 days, day-of, and daily while overdue (capped). Marking it returned or deleting it cancels all its alerts. Covered by a unit test on `loanAlertPlan` with `clockProvider` pinned.
- Same copy line never appears on consecutive days (unit test). With `balanceHidden` on, no notification text contains an amount.
- Tapping "Expense" on the notification opens the add form with Expense selected, from cold start and from background.
- Manifest has no SCHEDULE_EXACT_ALARM or USE_EXACT_ALARM, and the app builds with the dependency versions chosen.
- Widget "+ Expense" opens the add form. Balance widget shows hidden text when the setting is on, and updates within a minute of a new record.
- `flutter analyze`, `flutter test` and `design_guard_test` pass. Both themes checked.

## 6. Work split
**MANUAL (owner):**
- Decide: default on or off for daily reminders; the exact copy and tone (and language) of the message pool; whether balance widget exists at all.
- Play Console: no exact-alarm declaration needed if inexact only. Confirm the Data safety form answer (nothing new collected).
- Real-device testing on Android 13/14/15 plus an aggressive-battery OEM (Xiaomi, Oppo, Samsung), where inexact alarms and boot receivers are killed or delayed. No documentation of this was fetched, so this is a Guess about OEM behaviour that needs verification on devices.
- Widget artwork or screenshots for store listing.
- Flutter SDK upgrade decision if the plugin version requires it.

**AUTONOMOUS (Claude, in repo):**
- Pure planner functions and tests, notification service, settings UI, manifest and native widget XML/Kotlin, prefs wiring, shell hooks, CHANGELOG/decisions docs.

## 7. Effort and risks
- Effort: **M** for reminders + loan alerts + tap-to-add + quick-add widget. +S for the balance widget. +M if inline-text quick-add or FCM.
- Risks: (a) plugin version versus Flutter 3.44/Dart 3.12/compileSdk 37 requirement, which may force a toolchain upgrade for everyone, and this is the biggest unknown; (b) OEM battery killers dropping inexact alarms, so "every day" is best-effort; (c) notification fatigue, so keep defaults conservative; (d) balance on the home screen leaks privacy; (e) background-isolate DB writes (only if v2).
- Push back: do not build 50 notification types; do not request exact alarms; do not add Firebase for this. Also do not nag a user who already logged today.
