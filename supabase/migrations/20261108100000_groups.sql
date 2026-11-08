-- Groups schema: profiles, groups, members, expenses, shares, settlements.
-- All ids are client-generated UUIDs; money is bigint minor units; rows are
-- soft-deleted so realtime emits (RLS-filtered) UPDATE events and sync has
-- tombstones to pull.

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

-- ---------------------------------------------------------------- helpers

-- clock_timestamp() rather than now(): now() is the transaction START time, so
-- a long transaction would stamp rows older than a cursor another client has
-- already advanced past.
create or replace function private.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := pg_catalog.clock_timestamp();
  return new;
end;
$$;

-- ----------------------------------------------------------------- tables

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  display_name text not null check (length(display_name) between 1 and 60),
  avatar_url text,
  updated_at timestamptz not null default now()
);

create table public.groups (
  id uuid primary key,
  name text not null check (length(name) between 1 and 60),
  currency text not null check (length(currency) between 1 and 8),
  join_code text not null unique,
  simplify_debts boolean not null default false,
  -- Nullable + SET NULL (spec had NOT NULL): otherwise deleting the creator's
  -- auth user is blocked forever by this FK. See delete_my_account().
  created_by uuid references auth.users on delete set null,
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
  -- Denormalised from group_expenses so realtime can filter on group_id and
  -- RLS can use is_member(group_id) without a join. Set by upsert_expense.
  group_id uuid not null references public.groups on delete cascade,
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

-- Rate-limit ledger for join_group. Not exposed through the API.
create table private.join_attempts (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  at timestamptz not null default clock_timestamp()
);
alter table private.join_attempts enable row level security;

-- --------------------------------------------------------------- indexes
create index group_members_user_id_idx on public.group_members (user_id);
create index group_members_group_id_idx on public.group_members (group_id);
create index group_expenses_group_updated_idx on public.group_expenses (group_id, updated_at);
create index group_expenses_paid_by_idx on public.group_expenses (paid_by_member_id);
create index settlements_group_updated_idx on public.settlements (group_id, updated_at);
create index settlements_from_idx on public.settlements (from_member_id);
create index settlements_to_idx on public.settlements (to_member_id);
create index expense_shares_member_idx on public.expense_shares (member_id);
create index expense_shares_group_idx on public.expense_shares (group_id);
create index join_attempts_user_at_idx on private.join_attempts (user_id, at);

-- ------------------------------------------------------ updated_at triggers
create trigger profiles_touch before update on public.profiles
  for each row execute function private.touch_updated_at();
create trigger groups_touch before update on public.groups
  for each row execute function private.touch_updated_at();
create trigger group_members_touch before update on public.group_members
  for each row execute function private.touch_updated_at();
create trigger group_expenses_touch before update on public.group_expenses
  for each row execute function private.touch_updated_at();
create trigger settlements_touch before update on public.settlements
  for each row execute function private.touch_updated_at();

-- ------------------------------------------------- profile on signup trigger
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_name text;
begin
  v_name := nullif(pg_catalog.btrim(coalesce(
    nullif(new.raw_user_meta_data ->> 'full_name', ''),
    nullif(new.raw_user_meta_data ->> 'name', ''),
    pg_catalog.split_part(coalesce(new.email, ''), '@', 1)
  )), '');
  v_name := pg_catalog.left(coalesce(v_name, 'Member'), 60);

  insert into public.profiles (id, display_name)
  values (new.id, v_name)
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke execute on function private.handle_new_user() from public, anon, authenticated;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();
