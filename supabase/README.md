# Supabase backend

Postgres schema, RLS policies, RPCs and pgTAP tests for the groups feature, plus the
`delete-account` Edge Function. Design: `docs/superpowers/specs/2026-11-08-group-splitting-design.md`.

## Run the local stack

Needs Docker and the Supabase CLI (`brew install supabase/tap/supabase`).

```bash
supabase start        # first run pulls images; applies supabase/migrations/*
supabase db reset     # drop and re-apply every migration from scratch
supabase test db      # run supabase/tests/*.test.sql (pgTAP)
supabase status       # URLs and keys
supabase stop
```

`config.toml` has `project_id = "xpense"` (stable container names across
checkouts) and disables Studio, Storage, Edge Runtime and Analytics, which
nothing here uses and which are the slowest images to pull. Re-enable Studio if
you want a table browser. Never run `supabase db push` / `link` casually: those
target a hosted project.

## Client configuration (`--dart-define`)

`supabase status` prints the values. For the default local stack:

| Define | Value |
| --- | --- |
| `SUPABASE_URL` | `http://127.0.0.1:54321` (Android emulator: `http://10.0.2.2:54321`) |
| `SUPABASE_ANON_KEY` | `ANON_KEY` from `supabase status -o env`, or the newer `PUBLISHABLE_KEY` (`sb_publishable_...`) |

```bash
flutter run \
  --dart-define=SUPABASE_URL=http://10.0.2.2:54321 \
  --dart-define=SUPABASE_ANON_KEY=<anon key>
```

The local keys are the public Supabase demo keys and are safe to commit in docs.
For a hosted project, take the URL and anon/publishable key from
Project Settings > API. Never ship the `service_role` / secret key in the app.

## Layout

| File | Contents |
| --- | --- |
| `migrations/..._groups.sql` | tables, indexes, `updated_at` triggers, profile-on-signup trigger |
| `migrations/..._rls.sql` | `private.is_member`, RLS on every table, select-only policies |
| `migrations/..._rpc.sql` | all write RPCs and their grants |
| `migrations/..._realtime.sql` | `supabase_realtime` publication |
| `migrations/..._set_simplify.sql` | `set_simplify_debts` RPC (the group's simplify-debts switch) |
| `functions/delete-account/` | Edge Function: verifies the JWT, runs `delete_my_account()`, deletes the `auth.users` row |
| `templates/otp_code.html` | sign-in email showing the 6-digit code |
| `tests/*.test.sql` | pgTAP: RLS and profiles, expense invariants, membership/rate limit, simplify |

## Contract notes for the client

- Reads go through PostgREST (`from('group_expenses').select()`), writes only
  through RPCs. Group tables have no insert/update/delete policies.
- Every id is client-generated, so an outbox can replay any RPC safely.
  `upsert_expense` replaces the share set; `delete_*` are soft deletes and
  idempotent; a tombstoned row stays deleted if an old edit arrives later.
- Error `message` values are stable strings (`shares_sum_mismatch`,
  `not_a_member`, `balance_not_settled`, `rate_limited`, `already_claimed`, ...).
  SQLSTATEs: `42501` forbidden, `22023` bad input, `23505` conflict,
  `PT409` unsettled balance, `PT429` rate limited (PostgREST maps `PTxxx` to
  HTTP xxx).
- `join_group` returns `null` for an unknown code. It deliberately does not
  raise: a raise would roll back the failed-attempt row and the rate limit
  (10 failures / 10 minutes, then `PT429`) could never trigger.
- Sync cursor: `updated_at` is stamped with `clock_timestamp()` by trigger.
  A transaction that commits late can still land behind a cursor, so pull with
  a small overlap (for example cursor minus 5 s); upserts are idempotent.

## Out of scope

`delete_my_account()` anonymises the caller's memberships and deletes their
profile. Deleting the `auth.users` row needs the service role, so that step is
the `delete-account` Edge Function, which calls the RPC first. Deploy it by hand
with `supabase functions deploy delete-account`; `config.toml` keeps the local
edge runtime off. See SETUP.md § 5f.
