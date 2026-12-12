# 2.1 notes: reminders, loan alerts, home-screen widgets (stream F)

Branch `feat/2.1-notify`. No Firebase. No schema change (schemaVersion stays 8).

## (a) CHANGELOG lines

**Added**
- Daily reminder: one calm nudge at a time you choose (default 20:00), skipped on a day you have already logged something. 30 rotating lines, never the same one two days running.
- Loan alerts: a notification 3 days before a loan is due, on the day, then daily while overdue (at most 7). They stop when the loan is settled, repaid or deleted.
- Notification buttons "Expense" and "Income" open the add drawer with that type selected, also from a cold start.
- Settings → Reminders: daily reminder on/off and time, loan alerts on/off, and a switch for showing the balance on the balance widget.
- A Home card offers the reminder once. The notification permission is asked only when you tap "Turn on" or flip a switch in Settings.
- Home-screen widgets: Quick add (Expense / Income buttons) and Balance (shows dots unless you turn it on, and never while Hide amounts is on).
- Two notification channels, "Daily reminder" and "Loans due", so each can be muted on its own.

**Changed**
- Reminder settings are included in the Drive backup's settings block.

**Fixed**
- Nothing.

## (b) CLAUDE.md paragraphs

Add to **Layout** (under `features/`): `notifications` joins the feature list.

Add a new section after **Backup**:

> ## Reminders, loan alerts and widgets
>
> `features/notifications/`. Local only: **no Firebase, no push, no account**. `flutter_local_notifications` 22.x (23.x needs AGP 9; this repo is on AGP 8.11.1), `timezone`, `flutter_timezone`, `home_widget`.
>
> - **Inexact alarms only.** `zonedSchedule` with `AndroidScheduleMode.inexactAllowWhileIdle`. The manifest declares no exact-alarm permission of either kind and must not: a finance app is not an alarm or calendar app, and Play rejects the declaration. Delivery can lag a few minutes.
> - **POST_NOTIFICATIONS is requested in context**, by `ReminderActions` (Home card "Turn on", or a Settings switch), never at launch. Prefs say what the user wants; the OS permission is checked at schedule time (`notificationsAllowed`), so a restored backup with reminders "on" stays silent until this device allows it.
> - **Planning is pure** (`reminder_plan.dart`): `planDailyReminders` (rolling 14 days, skips today when a record was created today), `loanAlertPlan(loan, now)` (-3 days, due day, then daily overdue capped at 7, 09:00 local), `planLoanAlerts` (text; no amount when `balanceHiddenProvider`). Copy is `reminder_copy.dart`: 30 lines, picked by `epochDay * 7 % 30`, so consecutive days always differ. Time comes from `clockProvider`.
> - **The schedule is rebuilt, not patched.** `ReminderCoordinator.reschedule` replaces everything in our id ranges (daily 1000..1014, loans 2000000+). `reminderAutoSyncProvider` (watched by `HomeShell`) triggers it on start, resume, prefs / currency / Hide amounts change and, debounced 3s, on any data change. That is how settling a loan or logging an entry cancels its notification without a background task.
> - **`ReminderScheduler` / `WidgetBridge` are the seams.** Only `LocalNotificationScheduler` and `HomeWidgetBridge` touch plugins, and both are no-ops off Android. Tests use fakes (`test/reminders_test.dart`).
> - **Taps** become a `NotificationRoute` (`addExpense`, `addIncome`, `loans`) in `pendingNotificationRouteProvider`, a one-shot consumed by `HomeShell` with `ref.watch` (a cold start sets it before the shell exists). Notification buttons use `showsUserInterface: true`, so no background isolate and no second database connection. Widget buttons deep-link `xpense://add/expense|income`.
> - **Widgets are native XML** (`android/app/src/main/res/layout/widget_*.xml`, providers `QuickAddWidgetProvider`, `BalanceWidgetProvider`), coloured from `res/values/widget_colors.xml` (mint #41DFAD on graphite #1A1A1D). RemoteViews cannot read Flutter's theme, so these constants are the one place the palette is duplicated; `design_guard_test` does not scan them. The balance widget shows whatever string Dart last wrote under `balance_text`: a mask unless the user opted in (`widgetBalance`, off by default) and Hide amounts is off.
> - **R8**: `res/raw/keep.xml` keeps `ic_stat_xpense`. The plugin looks the icon up by name, so without it release builds silently show no notifications. Core library desugaring is on (plugin requirement).
> - Prefs (`ReminderPrefs`) follow the three-place rule and ride in the backup settings block under `reminders`.

Replace in **Docs to keep in sync** nothing. In **Testing** add: `reminders_test` (copy rotation, daily and loan planners against the in-memory DB, coordinator with a fake scheduler, routes, prefs wiring), `reminders_ui_test` (Home card, Settings section, light and dark at 1.3x).

## (c) docs/decisions.md rows

| Decision | Why |
| --- | --- |
| Reminders are local notifications with inexact alarms; no Firebase | Nothing here needs a server. FCM would only matter for group events while the app is closed, and would need a Firebase project, token storage and privacy-policy changes. |
| No SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM | A nudge does not need minute precision, and Play limits exact alarms to alarm and calendar apps. |
| flutter_local_notifications pinned to 22.x | 23.x requires AGP 9 / newer Gradle than the toolchain (AGP 8.11.1). Revisit with the Flutter upgrade. |
| One daily reminder with 30 rotating lines, not 50 notification types | Repeated copy fades, many types get muted. Deterministic by date, never the same line two days running. |
| Rolling 14-day one-shot schedule, not a repeating alarm | A repeating alarm cannot skip a day you already logged. The window is rebuilt on open, resume and data change. |
| Notification buttons open the app instead of saving inline | Avoids a background isolate and a second database connection, and keeps currency, category and split choices in the form. |
| Balance widget is opt-in and masked by Hide amounts | A home screen is visible without unlocking. |
| The "push notifications" row in decisions.md (line 42) is now partly out of date | Server push is still not built; local notifications are. Reword it. |

## (d) Privacy / data safety

- Everything is on-device. No data leaves the phone for reminders or widgets, so **Play Data safety answers do not change**.
- `docs/privacy-policy.md`: add one sentence under what the app does on the device: "Xpense can show reminder and loan-due notifications and home-screen widgets. These are created on your phone from your own data and nothing about them is sent anywhere."
- New permissions in the manifest: `POST_NOTIFICATIONS` (runtime, Android 13+) and `RECEIVE_BOOT_COMPLETED`. No exact-alarm permission.
- A loan notification can show a person's name (and the outstanding amount unless Hide amounts is on) on the lock screen. Hide amounts removes the amount, not the name. If you want names hidden too, that is a small change in `loanAlertBody`; say so.

## (e) Manual steps for the owner

1. Real-device testing, Android 13, 14 and 15, plus at least one aggressive-battery OEM (Xiaomi, Oppo, Samsung). Battery savers can delay or drop inexact alarms and block boot receivers. This is unverified: nothing here ran on a device.
2. Check on a device: the permission prompt appears once, only after "Turn on" / a Settings switch; the notification buttons open the right form from a cold start and from the background; the schedule survives a reboot; add both widgets from the widget picker and confirm the balance widget shows dots by default.
3. Notification time zone is read once per process from the OS (`flutter_timezone`). If the phone changes zone, the next app open fixes it; until then reminders fire at the old zone's wall time.
4. Decide whether names should be hidden in loan notifications (see d).
5. Widget store artwork or screenshots, if you want them in the listing.
6. Update `docs/privacy-policy.md` with the sentence above.

## (f) Not done, and why

- **Inline "250 lunch" reply from the notification.** Needs a background isolate with its own database connection; the research note rates it optional. Buttons open the form instead.
- **Light-mode widget variant.** The widgets are always graphite and mint, as specified.
- **Opening the system notification settings from the app.** The plugin has no API for it; when permission is blocked the app explains it on the island and in the Settings footer.
- **A visual check on an emulator.** Not allowed in this task. The Home card and Settings rows are covered by widget tests in light and dark at 1.3x text; the widgets themselves (XML) are not rendered by any test.
- **Existing tests:** none had to change. Off Android the scheduler and widget bridge do nothing, so the shell tests are unaffected.
- A debug APK and a release APK (arm64) built with the chosen versions. The release build is the one that exercises R8 and resource shrinking.
