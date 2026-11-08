# 00 · Research

Done on 2026-11-08. A claim is marked **unverified** when no primary source
confirmed it. Re-check versions on pub.dev before adding any dependency.

## How other apps split expenses

**Splitwise.** "Simplify debts" is a per-group setting. It reduces the number of
payments, not the totals. Splitwise's own help notes that it can make things
simpler for you while adding complexity for others
([help](https://splitwise.uservoice.com/knowledgebase/articles/107220-what-does-the-simplify-debts-setting-do)).
The loudest complaint is the free-tier daily expense cap, reportedly 3–5 a day,
with a countdown and ads
([Trustpilot](https://se.trustpilot.com/review/splitwise.com),
[Product Hunt](https://www.producthunt.com/products/splitwise/reviews)). The
exact cap is **unverified**. Users say they left for Tricount.

**Tricount.** Anyone who has the link gets full access, including deleting
expenses ([FAQ](https://tricount.com/en/who-can-access-my-tricount)). How it
handles placeholder members is **unverified**.

**Splid.** You don't need to sign up. A group can stay offline, or you can turn on
sync and others join with a code. Members are typed in by name or picked from
contacts
([WhistleOut](https://www.whistleout.com/CellPhones/Apps/splid-app-for-splitting-group-expenses),
[App Store](https://apps.apple.com/gb/app/splid-split-group-bills/id991473495)).
Join codes grew from 6 to 9 characters, which points to a brute-force concern.

**Settle Up.** You can invite by link or QR, and friends can see balances in a
browser without installing the app
([App Store](https://apps.apple.com/ca/app/id737534985)).

**Google Pay (India).** Splits happen inside a group chat of up to 20 people. The
split is even by default and each amount can be edited, and settling up is a
real UPI payment
([help](https://support.google.com/pay/india/answer/12025420?hl=en-IN)).
Sources are from 2021–23, so whether it still exists today is **unverified**.

### What we copy

1. **Defaults that make the common case one tap:** paid by me, split equally,
   everyone in the group ticked.
2. Exact / percent / shares sit **behind** one secondary control, never on the
   first screen.
3. **Placeholder members**, typed in by name and claimed when the person joins.
4. Join by **9-character code or QR**.
5. **No daily cap, no ads.** Splitwise's backlash is the opportunity.
6. Simplify debts is **opt-in**, and the per-pair view is always available.

## Supabase and Flutter

| Package | Version seen | Note |
| --- | --- | --- |
| `supabase_flutter` | 2.18.3 (a 3.0.0-dev prerelease exists) | Use the stable 2.x |
| `google_sign_in` | 7.2.0 | Breaking API from v6 |
| `powersync` | 2.6.1 | Not adopted (see the decision log) |
| `brick_offline_first_with_supabase` | 2.1.0, about 16 months old | Not adopted |

**Native Google sign-in**
([docs](https://supabase.com/docs/guides/auth/social-login/auth-google)):
1. Call `GoogleSignIn.instance.initialize(serverClientId: <web client id>)`.
2. Call `authenticate()`, or `attemptLightweightAuthentication()` for a silent sign-in.
3. Read the ID token from `account.authentication.idToken`.
4. If you need scopes, get them from `account.authorizationClient.authorizationForScopes([...])`,
   falling back to `authorizeScopes`. **Access tokens come from here in v7**.
5. Pass the tokens to `supabase.auth.signInWithIdToken(provider: OAuthProvider.google, idToken:, accessToken:)`.

You need an Android OAuth client for **each** signing SHA-1, debug and release,
plus a web client. All of them go in the Supabase Google provider, with the web
client first.

**Email OTP** ([docs](https://supabase.com/docs/guides/auth/auth-email-passwordless)):
call `signInWithOtp(email:)`, then `verifyOtp(type: OtpType.email, token:, email:)`.
The magic-link email template must contain `{{ .Token }}`. You can request a
code once every 60 seconds, and it expires after 1 hour. The built-in SMTP is
only meant for development, so use a custom SMTP provider before launch.

**RLS** ([docs](https://supabase.com/docs/guides/database/postgres/row-level-security)):
- A policy on `group_members` that queries `group_members` recurses and fails
  with `42P17`. The fix is a `security definer` helper in a non-exposed schema,
  with `search_path = ''` and every name fully qualified.
- Write `(select auth.uid())` so Postgres evaluates it once per statement.
- Index every column a policy filters on.

**Realtime** ([docs](https://supabase.com/docs/guides/realtime/postgres-changes)):
- A table must be added to the `supabase_realtime` publication.
- RLS is checked for each subscriber.
- DELETE events are **not** RLS-filtered, so we soft-delete and get UPDATE events instead.

## Debt simplification (standard algorithm)

1. Compute each member's net: paid − owed ± settlements.
2. Split members into creditors and debtors.
3. Repeatedly match the largest debtor with the largest creditor, and transfer
   the smaller of the two amounts.

This produces at most n−1 transfers. The true minimum is NP-hard, and greedy is
close to it. **Ties must break deterministically** (by member id), or two
devices show different plans.

## Splitting money

Store integers.
- **Equal split:** floor each share, then hand the remainder out one minor unit
  at a time in a deterministic order (sorted member id). For example,
  1000 ÷ 3 = 334 / 333 / 333.
- **Weights** (percent or shares): use the largest-remainder method.
- **Exact amounts:** the amounts must sum to the total.

Spliit uses a deterministic tie-break of this kind
([PR](https://github.com/spliit-app/spliit/pull/462)).
