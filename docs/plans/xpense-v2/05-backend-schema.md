# 05 · Backend schema, RLS and RPCs

**Goal:** set up the Supabase Postgres schema for groups, members, expenses,
shares and settlements. Row Level Security (RLS) is the security boundary.
Postgres functions called from the client (RPCs) handle every write that has an
invariant attached.

**Branch:** `phase/05-backend`. The SQL lives in `supabase/migrations/` and is
applied with the Supabase CLI (`supabase db push`). Use `supabase start` for a
local stack while developing.

## Principles

- **Every id is a UUID generated on the client.** The phone can create an
  expense offline and send the same id later, so a retry is idempotent.
- **Money is `bigint` minor units.** Never `numeric` with decimals, never floats.
- **Rows are soft-deleted** (`deleted_at`), and every table has an `updated_at`
  maintained by a trigger. Soft delete gives Realtime an UPDATE event, which RLS
  filters. A DELETE event is not RLS-filtered. Soft delete also gives sync a
  tombstone to pull.
- **Payer and shares reference `group_members.id`, never `auth.users.id`.**
  That is what lets placeholder members take part in expenses.
- **The server is authoritative.** Clients can't write tables directly when an
  invariant is involved. Those writes go through RPCs.

## Tables (`0001_groups.sql`)

```sql
create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  display_name text not null check (length(display_name) between 1 and 60),
  avatar_url text,
  updated_at timestamptz not null default now()
);

create table public.groups (
  id uuid primary key,
  name text not null check (length(name) between 1 and 60),
  currency text not null,                 -- ISO code, matches kCurrencies
  join_code text not null unique,         -- 9 chars, see below
  simplify_debts boolean not null default false,
  created_by uuid not null references auth.users,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.group_members (
  id uuid primary key,
  group_id uuid not null references public.groups on delete cascade,
  user_id uuid references auth.users,     -- null = placeholder
  display_name text not null check (length(display_name) between 1 and 60),
  role text not null default 'member' check (role in ('owner','member')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  left_at timestamptz,
  unique (group_id, user_id)              -- one membership per real user
);

create table public.group_expenses (
  id uuid primary key,
  group_id uuid not null references public.groups on delete cascade,
  paid_by_member_id uuid not null references public.group_members,
  amount_minor bigint not null check (amount_minor > 0),
  description text,
  category_name text,                     -- name, not id: categories are per-device
  occurred_at timestamptz not null,
  split_mode text not null check (split_mode in ('equal','exact','percent','shares')),
  created_by_member_id uuid not null references public.group_members,
  updated_by_member_id uuid not null references public.group_members,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.expense_shares (
  expense_id uuid not null references public.group_expenses on delete cascade,
  member_id uuid not null references public.group_members,
  owed_minor bigint not null check (owed_minor >= 0),
  weight numeric,                         -- percent/shares input, for re-editing only
  primary key (expense_id, member_id)
);

create table public.settlements (
  id uuid primary key,
  group_id uuid not null references public.groups on delete cascade,
  from_member_id uuid not null references public.group_members,
  to_member_id uuid not null references public.group_members,
  amount_minor bigint not null check (amount_minor > 0),
  occurred_at timestamptz not null,
  created_by_member_id uuid not null references public.group_members,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (from_member_id <> to_member_id)
);
```

**Indexes:** `group_members(user_id)`, `group_members(group_id)`,
`group_expenses(group_id, updated_at)`, `settlements(group_id, updated_at)`
and `expense_shares(member_id)`. These cover every policy filter and the sync
pull query.

**Why `category_name` and not an id:** categories are a local table on each
device. When an expense syncs to a friend, it carries the name. If the friend
has a category with that name (case-insensitive), it is used. Otherwise their
mirrored record gets no category. No category table is shared.

## RLS (`0002_rls.sql`)

```sql
create schema if not exists private;

create or replace function private.is_member(gid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid and m.user_id = (select auth.uid()) and m.left_at is null
  );
$$;
```

Turn RLS on for every table. The policies:

| Table | select | insert / update / delete |
| --- | --- | --- |
| `profiles` | yourself, plus profiles of users who share a group with you | only your own row |
| `groups` | `private.is_member(id)` | **none**, RPC only |
| `group_members` | `private.is_member(group_id)` | **none**, RPC only |
| `group_expenses` | `private.is_member(group_id)` | **none**, RPC only |
| `expense_shares` | member of the expense's group (via a join in the helper) | **none**, RPC only |
| `settlements` | `private.is_member(group_id)` | **none**, RPC only |

The client therefore **never reads `join_code` of a group it isn't in**. It
can't, because select requires membership.

## RPCs (`0003_rpc.sql`)

Every RPC is `security definer`, uses `set search_path = ''`, checks
`auth.uid() is not null` first, and is granted to `authenticated` only.

| Function | Does | Rejects |
| --- | --- | --- |
| `create_group(id, name, currency, placeholder_names text[])` | Inserts the group with a fresh code, the caller as owner member, and the placeholders | duplicate id (idempotent: return the existing row if the caller created it) |
| `join_group(code)` → group + placeholder list | Finds the group by code and inserts the caller's membership | an unknown code, after rate-limit accounting; a deleted group; a caller who is already a member (returns the group, not an error) |
| `claim_placeholder(member_id)` | Sets `user_id = auth.uid()` on a placeholder, and deletes the empty membership row `join_group` made, **re-pointing nothing**, because that row has no expenses yet | an already-claimed member; a caller who isn't in that group |
| `add_placeholder(group_id, name)` | Adds a name | non-members |
| `regenerate_join_code(group_id)` | Owner only | non-owners |
| `leave_group(group_id)` | Sets `left_at`. The member's history stays | a non-zero balance (the client shows "settle first") |
| `upsert_expense(expense jsonb, shares jsonb)` | Upserts the expense and **replaces** its shares in one transaction, and sets `updated_by_member_id` | shares that don't sum to `amount_minor`; a member that isn't in the group; an empty share list; a non-member caller |
| `delete_expense(id)` | Soft delete | non-members |
| `record_settlement(row jsonb)` / `delete_settlement(id)` | Upsert / soft delete | members from another group, amount ≤ 0 |

**Join code:** 9 characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789`. The 0/O/1/I
are excluded. Generate it with `gen_random_bytes`, and retry on a unique
violation.

**Rate limit:** add a `private.join_attempts(user_id, at)` table. `join_group`
rejects a caller after 10 failed attempts in 10 minutes. 31⁹ ≈ 2.6×10¹³ codes
plus that limit makes guessing impractical.

## Realtime (`0004_realtime.sql`)

```sql
alter publication supabase_realtime
  add table public.group_expenses, public.expense_shares,
            public.settlements, public.group_members, public.groups;
```

The client subscribes to a channel per group, filtered by `group_id=eq.<id>`.
`expense_shares` has no `group_id` column, so it can't be filtered that way.
Instead, the client treats an `expense_shares` event as a "re-fetch this
expense" signal. Alternatively, add a denormalised `group_id` column to
`expense_shares`. **Decide this while implementing.** Adding the column is
simpler, and it is what I'd do.

## Tests (`supabase/tests/*.sql`, pgTAP, run with `supabase test db`)

- A non-member can't select a group, its members, expenses or settlements.
- `upsert_expense` with shares summing to the amount minus 1 raises an error.
- `upsert_expense` sent twice with the same id is idempotent, and the shares are replaced, not appended.
- `claim_placeholder` on a member that is already claimed raises an error.
- `join_group` with a bad code 11 times gets rate-limited.
- `leave_group` with a balance raises an error.

## Exit criteria

- [ ] `supabase db reset` on a clean local stack applies every migration.
- [ ] All pgTAP tests pass.
- [ ] Manual check with the anon key and two test users: user B can't see A's group until B joins it.
- [ ] `supabase/README.md` explains how to run the local stack and the tests.
