# 10 · Release

**Goal:** ship v1.0.6 (Phases 1–3) and then v1.1.0 (Phases 4–9) without
breaking existing installs or store policy.

## v1.0.6: cleanup release

- Bump `pubspec.yaml` to `1.0.6+7`.
- `CHANGELOG.md`:
  - **Fixed:** refresh during search, dialog crashes.
  - **Changed:** larger tap targets, smoother Home.
  - **Removed:** the Xpy mascot.
- Run the release build from `CLAUDE.md`. Sign it with the v1.0.3+ keystore, and
  check that it installs **over** v1.0.5 on a real device.
- Archive `build/symbols/1.0.6` (needed to read obfuscated crash stacks).

## v1.1.0: groups release

**The cloud boundary changes in this release.** Until now, data left the device
only for your own Drive. Group data now lives on a Supabase server that other
people can read. That puts these items on the **mandatory** list:

1. **Privacy policy update.** Say what is stored on the server (display name,
   email, group names, the group expenses you share and settlements), who can
   see it (members of that group), where it is hosted (the Supabase region), and
   how to delete it.
2. **Account deletion.** Play requires in-app account deletion for any app with
   account creation, plus a web link.
   - Add `delete_my_account()`, a server RPC. It anonymises your
     `group_members` rows: the display name becomes "Former member" and
     `user_id` becomes null, so other people's balances stay intact. It then
     deletes `profiles` and the auth user through an Edge Function that holds
     the service role.
   - Put the button in Settings → Account.
3. **Play Data safety form.** Update it for email, name, user ID, and "financial
   info: other" (group expenses). Data is collected for app functionality and
   is not shared with third parties.
4. **Custom SMTP** is configured. The built-in Supabase SMTP is only meant for development.
5. **OAuth consent screen:** check the app name, logo and support email, and
   that it is published, not in testing.

**Build and docs:**
- Bump to `1.1.0+8`. Release builds need
  `--dart-define-from-file=env/prod.json`. Add that to the `SETUP.md` release
  checklist. A release without the defines silently hides Groups, so add a
  check that fails the build script when the values are empty.
- `CHANGELOG.md`:
  - **Added:** Groups, split expenses, settle up, sign-in.
  - **Changed:** Settings moved to the avatar, amounts accept decimals.
- `README.md`: a Groups paragraph, and the architecture with Supabase. Keep it
  prose, with no changelog.
- `CLAUDE.md`: the new tables, the mirror invariant, the balance formula, the
  sync rules, the `features/groups` and `features/account` layout, and the
  "sign-in only unlocks Groups" rule next to the existing backup rule.
- `SETUP.md`: the Supabase project, the OAuth clients for each SHA-1, SMTP, the
  env files, and how to run `supabase db push` for production.

**Rollout:**
1. Run an internal-testing track on Play with 3–5 friends for a week, on real
   group dinners.
2. Watch the Supabase logs for RLS denials and RPC errors.
3. Then go to production.

## Final regression (both releases)

- [ ] Fresh install with no sign-in: onboarding → add records → backup → restore
      all behave exactly as in v1.0.5.
- [ ] Upgrade from v1.0.5 with real data: every record, loan and project is
      unchanged, and the balance is unchanged (no groups means a net position of 0).
- [ ] Restore a v1.0.5 backup on v1.1.0: it migrates v7→v8 cleanly.
- [ ] `flutter analyze` is clean, `flutter test` is green, and `supabase test db` is green.
