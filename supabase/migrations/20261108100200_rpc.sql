-- RPCs: every write with an invariant goes through here.
--
-- Conventions
--   * security definer, search_path = '', fully-qualified names.
--   * auth.uid() is checked first; EXECUTE is revoked from public/anon and
--     granted to authenticated only.
--   * All ids come from the client, so every call is idempotent: a retry of the
--     same payload from the offline outbox converges on the same state.
--   * Errors carry a stable machine-readable message and an SQLSTATE:
--       28000 not_authenticated      42501 not_a_member (also used for "not found"
--       22023 invalid_* / bad input        / wrong group, so ids can't be probed)
--       23505 conflict               PT409 balance_not_settled
--       PT429 rate_limited           (PTxxx -> HTTP xxx in PostgREST)

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- helpers

create or replace function private.caller_member(gid uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select m.id from public.group_members m
  where m.group_id = gid and m.user_id = (select auth.uid()) and m.left_at is null;
$$;

create or replace function private.display_name_for(uid uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select p.display_name from public.profiles p where p.id = uid), 'Member');
$$;

-- 9 chars from a 32-symbol alphabet (no 0/O/1/I). 256 % 32 = 0, so the modulo
-- introduces no bias. 32^9 ~ 3.5e13 combinations.
create or replace function private.generate_join_code()
returns text language plpgsql volatile set search_path = '' as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea := extensions.gen_random_bytes(9);
  v_code text := '';
  i int;
begin
  for i in 0..8 loop
    v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, i) % 32) + 1, 1);
  end loop;
  return v_code;
end;
$$;

-- net > 0: the group owes this member. net < 0: this member owes the group.
create or replace function private.member_balance(mid uuid, gid uuid)
returns bigint language sql stable security definer set search_path = '' as $$
  select
    coalesce((select sum(e.amount_minor) from public.group_expenses e
              where e.group_id = gid and e.paid_by_member_id = mid and e.deleted_at is null), 0)
  - coalesce((select sum(s.owed_minor) from public.expense_shares s
              join public.group_expenses e on e.id = s.expense_id
              where e.group_id = gid and s.member_id = mid and e.deleted_at is null), 0)
  + coalesce((select sum(t.amount_minor) from public.settlements t
              where t.group_id = gid and t.from_member_id = mid and t.deleted_at is null), 0)
  - coalesce((select sum(t.amount_minor) from public.settlements t
              where t.group_id = gid and t.to_member_id = mid and t.deleted_at is null), 0);
$$;

-- Hand ownership to the longest-standing other active real member, if any.
create or replace function private.transfer_ownership(gid uuid, leaving_member uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_successor uuid;
begin
  select m.id into v_successor from public.group_members m
  where m.group_id = gid and m.id <> leaving_member
    and m.user_id is not null and m.left_at is null
  order by m.created_at, m.id limit 1;

  if v_successor is not null then
    update public.group_members set role = 'owner' where id = v_successor;
    update public.group_members set role = 'member' where id = leaving_member;
  end if;
end;
$$;

-- {group, members, placeholders}. Only called after a membership check.
create or replace function private.group_payload(gid uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'group', (select to_jsonb(g) from public.groups g where g.id = gid),
    'members', coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at, m.id)
                         from public.group_members m where m.group_id = gid), '[]'::jsonb),
    'placeholders', coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at, m.id)
                              from public.group_members m
                              where m.group_id = gid and m.user_id is null and m.left_at is null),
                             '[]'::jsonb)
  );
$$;

revoke execute on function
  private.caller_member(uuid), private.display_name_for(uuid),
  private.generate_join_code(), private.member_balance(uuid, uuid),
  private.transfer_ownership(uuid, uuid), private.group_payload(uuid)
  from public, anon, authenticated;

-- ------------------------------------------------------------- create_group
-- Idempotent on p_id. Optional p_owner_member_id / p_placeholder_ids let the
-- client pre-assign member ids so its local cache matches the server.
create or replace function public.create_group(
  p_id uuid,
  p_name text,
  p_currency text,
  p_placeholder_names text[] default '{}',
  p_owner_member_id uuid default null,
  p_placeholder_ids uuid[] default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_existing public.groups;
  v_name text;
  v_names text[] := coalesce(p_placeholder_names, '{}');
  v_owner uuid := coalesce(p_owner_member_id, pg_catalog.gen_random_uuid());
  v_constraint text;
  v_tries int := 0;
  v_code text;
  i int;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if p_id is null then raise exception 'invalid_id' using errcode = '22023'; end if;

  select * into v_existing from public.groups where id = p_id;
  if found then
    if v_existing.created_by = v_uid then
      return private.group_payload(p_id);          -- idempotent retry
    end if;
    raise exception 'conflict' using errcode = '23505';
  end if;

  v_name := pg_catalog.btrim(coalesce(p_name, ''));
  if length(v_name) not between 1 and 60 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_currency is null or length(pg_catalog.btrim(p_currency)) not between 1 and 8 then
    raise exception 'invalid_currency' using errcode = '22023';
  end if;
  if p_placeholder_ids is not null
     and coalesce(array_length(p_placeholder_ids, 1), 0) <> coalesce(array_length(v_names, 1), 0) then
    raise exception 'placeholder_ids_mismatch' using errcode = '22023';
  end if;

  -- Insert with a fresh code; retry on a join_code collision.
  loop
    v_tries := v_tries + 1;
    v_code := private.generate_join_code();
    begin
      insert into public.groups (id, name, currency, join_code, created_by)
      values (p_id, v_name, pg_catalog.btrim(p_currency), v_code, v_uid);
      exit;
    exception when unique_violation then
      get stacked diagnostics v_constraint = constraint_name;
      if v_constraint is distinct from 'groups_join_code_key' or v_tries >= 5 then
        raise;
      end if;
    end;
  end loop;

  insert into public.group_members (id, group_id, user_id, display_name, role)
  values (v_owner, p_id, v_uid, private.display_name_for(v_uid), 'owner');

  for i in 1..coalesce(array_length(v_names, 1), 0) loop
    if length(pg_catalog.btrim(v_names[i])) not between 1 and 60 then
      raise exception 'invalid_placeholder_name' using errcode = '22023';
    end if;
    insert into public.group_members (id, group_id, user_id, display_name)
    values (coalesce(p_placeholder_ids[i], pg_catalog.gen_random_uuid()), p_id, null,
            pg_catalog.btrim(v_names[i]));
  end loop;

  return private.group_payload(p_id);
end;
$$;

-- --------------------------------------------------------------- join_group
-- Returns {group, members, placeholders}, or NULL for an unknown / deleted
-- code. NULL rather than an exception, on purpose: raising would roll back the
-- failed-attempt row and the rate limit could never accumulate.
create or replace function public.join_group(p_code text, p_member_id uuid default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(pg_catalog.btrim(coalesce(p_code, '')));
  v_group public.groups;
  v_member public.group_members;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;

  delete from private.join_attempts where at < pg_catalog.clock_timestamp() - interval '1 day';

  if (select count(*) from private.join_attempts a
      where a.user_id = v_uid and a.at > pg_catalog.clock_timestamp() - interval '10 minutes') >= 10 then
    raise exception 'rate_limited' using errcode = 'PT429';
  end if;

  select * into v_group from public.groups g
  where g.join_code = v_code and g.deleted_at is null;

  if not found then
    insert into private.join_attempts (user_id) values (v_uid);
    return null;
  end if;

  select * into v_member from public.group_members m
  where m.group_id = v_group.id and m.user_id = v_uid for update;

  if found then
    if v_member.left_at is not null then            -- rejoin
      update public.group_members set left_at = null where id = v_member.id;
    end if;
  else
    insert into public.group_members (id, group_id, user_id, display_name)
    values (coalesce(p_member_id, pg_catalog.gen_random_uuid()), v_group.id, v_uid,
            private.display_name_for(v_uid));
  end if;

  return private.group_payload(v_group.id);
end;
$$;

-- --------------------------------------------------------- claim_placeholder
-- Caller must already be a member (via join_group). Their fresh, history-free
-- membership row is deleted and the placeholder is bound to them instead.
create or replace function public.claim_placeholder(p_member_id uuid)
returns public.group_members
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_target public.group_members;
  v_me public.group_members;
  v_result public.group_members;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;

  select * into v_target from public.group_members where id = p_member_id for update;
  if not found then raise exception 'not_a_member' using errcode = '42501'; end if;

  select * into v_me from public.group_members
  where group_id = v_target.group_id and user_id = v_uid for update;
  if not found or v_me.left_at is not null then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  if v_target.user_id = v_uid then return v_target; end if;    -- idempotent retry
  if v_target.user_id is not null or v_target.left_at is not null then
    raise exception 'already_claimed' using errcode = '23505';
  end if;
  if v_me.role = 'owner' then
    raise exception 'owner_cannot_claim' using errcode = '22023';
  end if;

  if exists (select 1 from public.group_expenses e
             where e.group_id = v_me.group_id
               and v_me.id in (e.paid_by_member_id, e.created_by_member_id, e.updated_by_member_id))
     or exists (select 1 from public.expense_shares s where s.member_id = v_me.id)
     or exists (select 1 from public.settlements t
                where t.group_id = v_me.group_id
                  and v_me.id in (t.from_member_id, t.to_member_id, t.created_by_member_id)) then
    raise exception 'has_history' using errcode = '22023';
  end if;

  delete from public.group_members where id = v_me.id;
  update public.group_members set user_id = v_uid
  where id = v_target.id returning * into v_result;
  return v_result;
end;
$$;

-- ------------------------------------------------------------ add_placeholder
create or replace function public.add_placeholder(p_group_id uuid, p_name text, p_id uuid default null)
returns public.group_members
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_name text := pg_catalog.btrim(coalesce(p_name, ''));
  v_id uuid := coalesce(p_id, pg_catalog.gen_random_uuid());
  v_row public.group_members;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if private.caller_member(p_group_id) is null then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if length(v_name) not between 1 and 60 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;

  select * into v_row from public.group_members where id = v_id;
  if found then
    if v_row.group_id = p_group_id and v_row.user_id is null then return v_row; end if;
    raise exception 'conflict' using errcode = '23505';
  end if;

  insert into public.group_members (id, group_id, user_id, display_name)
  values (v_id, p_group_id, null, v_name) returning * into v_row;
  return v_row;
end;
$$;

-- ---------------------------------------------------- regenerate_join_code
create or replace function public.regenerate_join_code(p_group_id uuid)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_code text;
  v_tries int := 0;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not exists (select 1 from public.group_members m
                 where m.group_id = p_group_id and m.user_id = v_uid
                   and m.left_at is null and m.role = 'owner') then
    raise exception 'not_owner' using errcode = '42501';
  end if;

  loop
    v_tries := v_tries + 1;
    v_code := private.generate_join_code();
    begin
      update public.groups set join_code = v_code where id = p_group_id;
      return v_code;
    exception when unique_violation then
      if v_tries >= 5 then raise; end if;
    end;
  end loop;
end;
$$;

-- ---------------------------------------------------------------- leave_group
-- Soft leave: history stays. Rejects while the member's net balance is non-zero.
-- A leaving owner hands ownership to the longest-standing other member.
create or replace function public.leave_group(p_group_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_me public.group_members;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;

  select * into v_me from public.group_members
  where group_id = p_group_id and user_id = v_uid for update;
  if not found then raise exception 'not_a_member' using errcode = '42501'; end if;
  if v_me.left_at is not null then return; end if;               -- idempotent

  if private.member_balance(v_me.id, p_group_id) <> 0 then
    raise exception 'balance_not_settled' using errcode = 'PT409';
  end if;

  update public.group_members set left_at = pg_catalog.clock_timestamp() where id = v_me.id;
  if v_me.role = 'owner' then
    perform private.transfer_ownership(p_group_id, v_me.id);
  end if;
end;
$$;

-- ------------------------------------------------------------- upsert_expense
-- p_expense: {id, group_id, paid_by_member_id, amount_minor, description?,
--             category_name?, occurred_at, split_mode}
-- p_shares : [{member_id, owed_minor, weight?}, ...]  (replaces existing shares)
-- A tombstoned expense stays deleted: the call returns the tombstone unchanged.
create or replace function public.upsert_expense(p_expense jsonb, p_shares jsonb)
returns public.group_expenses
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_gid uuid;
  v_payer uuid;
  v_amount bigint;
  v_mode text;
  v_occurred timestamptz;
  v_caller uuid;
  v_existing public.group_expenses;
  v_row public.group_expenses;
  v_n int;
  v_distinct int;
  v_bad int;
  v_sum bigint;
  v_in_group int;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if p_expense is null or jsonb_typeof(p_expense) <> 'object' then
    raise exception 'invalid_expense' using errcode = '22023';
  end if;
  if p_shares is null or jsonb_typeof(p_shares) <> 'array' or jsonb_array_length(p_shares) = 0 then
    raise exception 'empty_shares' using errcode = '22023';
  end if;

  v_id := (p_expense ->> 'id')::uuid;
  v_gid := (p_expense ->> 'group_id')::uuid;
  v_payer := (p_expense ->> 'paid_by_member_id')::uuid;
  v_amount := (p_expense ->> 'amount_minor')::bigint;
  v_mode := p_expense ->> 'split_mode';
  v_occurred := (p_expense ->> 'occurred_at')::timestamptz;
  if v_id is null or v_gid is null or v_payer is null or v_occurred is null then
    raise exception 'invalid_expense' using errcode = '22023';
  end if;
  if v_amount is null or v_amount <= 0 then
    raise exception 'invalid_amount' using errcode = '22023';
  end if;
  if v_mode is null or v_mode not in ('equal','exact','percent','shares') then
    raise exception 'invalid_split_mode' using errcode = '22023';
  end if;

  v_caller := private.caller_member(v_gid);
  if v_caller is null then raise exception 'not_a_member' using errcode = '42501'; end if;

  select * into v_existing from public.group_expenses where id = v_id for update;
  if found then
    if v_existing.group_id <> v_gid then
      raise exception 'not_a_member' using errcode = '42501';   -- no cross-group moves / probing
    end if;
    if v_existing.deleted_at is not null then return v_existing; end if;
  end if;

  if not exists (select 1 from public.group_members m where m.id = v_payer and m.group_id = v_gid) then
    raise exception 'member_not_in_group' using errcode = '22023';
  end if;

  select count(*), count(distinct s.member_id), coalesce(sum(s.owed_minor), 0),
         count(*) filter (where s.member_id is null or s.owed_minor is null or s.owed_minor < 0)
    into v_n, v_distinct, v_sum, v_bad
  from jsonb_to_recordset(p_shares) as s(member_id uuid, owed_minor bigint, weight numeric);

  if v_bad > 0 then raise exception 'invalid_shares' using errcode = '22023'; end if;
  if v_distinct <> v_n then raise exception 'duplicate_share_member' using errcode = '22023'; end if;
  if v_sum <> v_amount then raise exception 'shares_sum_mismatch' using errcode = '22023'; end if;

  select count(*) into v_in_group
  from public.group_members m
  where m.group_id = v_gid
    and m.id in (select s.member_id from jsonb_to_recordset(p_shares)
                 as s(member_id uuid, owed_minor bigint, weight numeric));
  if v_in_group <> v_n then raise exception 'member_not_in_group' using errcode = '22023'; end if;

  insert into public.group_expenses as e (
    id, group_id, paid_by_member_id, amount_minor, description, category_name,
    occurred_at, split_mode, created_by_member_id, updated_by_member_id
  ) values (
    v_id, v_gid, v_payer, v_amount, p_expense ->> 'description', p_expense ->> 'category_name',
    v_occurred, v_mode, v_caller, v_caller
  )
  on conflict (id) do update set
    paid_by_member_id = excluded.paid_by_member_id,
    amount_minor = excluded.amount_minor,
    description = excluded.description,
    category_name = excluded.category_name,
    occurred_at = excluded.occurred_at,
    split_mode = excluded.split_mode,
    updated_by_member_id = excluded.updated_by_member_id
  returning * into v_row;

  -- Replace shares: upsert the new set, drop the rest (fewer DELETE events
  -- than delete-all-then-insert).
  insert into public.expense_shares (expense_id, group_id, member_id, owed_minor, weight)
  select v_id, v_gid, s.member_id, s.owed_minor, s.weight
  from jsonb_to_recordset(p_shares) as s(member_id uuid, owed_minor bigint, weight numeric)
  on conflict (expense_id, member_id) do update set
    owed_minor = excluded.owed_minor, weight = excluded.weight;

  delete from public.expense_shares x
  where x.expense_id = v_id
    and x.member_id not in (select s.member_id from jsonb_to_recordset(p_shares)
                            as s(member_id uuid, owed_minor bigint, weight numeric));

  return v_row;
end;
$$;

-- --------------------------------------------------------------- delete_expense
create or replace function public.delete_expense(p_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_exp public.group_expenses;
  v_caller uuid;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into v_exp from public.group_expenses where id = p_id for update;
  if not found then raise exception 'not_a_member' using errcode = '42501'; end if;
  v_caller := private.caller_member(v_exp.group_id);
  if v_caller is null then raise exception 'not_a_member' using errcode = '42501'; end if;
  if v_exp.deleted_at is not null then return; end if;           -- idempotent

  update public.group_expenses
  set deleted_at = pg_catalog.clock_timestamp(), updated_by_member_id = v_caller
  where id = p_id;
end;
$$;

-- ------------------------------------------------------------ record_settlement
-- p_row: {id, group_id, from_member_id, to_member_id, amount_minor, occurred_at}
-- Upsert; a tombstoned settlement stays deleted.
create or replace function public.record_settlement(p_row jsonb)
returns public.settlements
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_gid uuid;
  v_from uuid;
  v_to uuid;
  v_amount bigint;
  v_occurred timestamptz;
  v_caller uuid;
  v_existing public.settlements;
  v_row public.settlements;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if p_row is null or jsonb_typeof(p_row) <> 'object' then
    raise exception 'invalid_settlement' using errcode = '22023';
  end if;

  v_id := (p_row ->> 'id')::uuid;
  v_gid := (p_row ->> 'group_id')::uuid;
  v_from := (p_row ->> 'from_member_id')::uuid;
  v_to := (p_row ->> 'to_member_id')::uuid;
  v_amount := (p_row ->> 'amount_minor')::bigint;
  v_occurred := (p_row ->> 'occurred_at')::timestamptz;
  if v_id is null or v_gid is null or v_from is null or v_to is null or v_occurred is null then
    raise exception 'invalid_settlement' using errcode = '22023';
  end if;
  if v_amount is null or v_amount <= 0 then
    raise exception 'invalid_amount' using errcode = '22023';
  end if;
  if v_from = v_to then raise exception 'same_member' using errcode = '22023'; end if;

  v_caller := private.caller_member(v_gid);
  if v_caller is null then raise exception 'not_a_member' using errcode = '42501'; end if;

  select * into v_existing from public.settlements where id = v_id for update;
  if found then
    if v_existing.group_id <> v_gid then
      raise exception 'not_a_member' using errcode = '42501';
    end if;
    if v_existing.deleted_at is not null then return v_existing; end if;
  end if;

  if (select count(*) from public.group_members m
      where m.group_id = v_gid and m.id in (v_from, v_to)) <> 2 then
    raise exception 'member_not_in_group' using errcode = '22023';
  end if;

  insert into public.settlements as t (
    id, group_id, from_member_id, to_member_id, amount_minor, occurred_at, created_by_member_id
  ) values (v_id, v_gid, v_from, v_to, v_amount, v_occurred, v_caller)
  on conflict (id) do update set
    from_member_id = excluded.from_member_id,
    to_member_id = excluded.to_member_id,
    amount_minor = excluded.amount_minor,
    occurred_at = excluded.occurred_at
  returning * into v_row;
  return v_row;
end;
$$;

create or replace function public.delete_settlement(p_id uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_row public.settlements;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into v_row from public.settlements where id = p_id for update;
  if not found or private.caller_member(v_row.group_id) is null then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if v_row.deleted_at is not null then return; end if;
  update public.settlements set deleted_at = pg_catalog.clock_timestamp() where id = p_id;
end;
$$;

-- ----------------------------------------------------------- delete_my_account
-- Anonymises the caller's memberships (history and balances stay intact under
-- "Former member"), detaches group ownership records and deletes the profile.
-- It does NOT delete the auth.users row: that needs the service role (admin
-- API / edge function) and is out of scope here. Run this RPC first, then
-- delete the auth user server-side.
create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_owned record;
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;

  for v_owned in
    select m.id, m.group_id from public.group_members m
    where m.user_id = v_uid and m.role = 'owner' and m.left_at is null
  loop
    perform private.transfer_ownership(v_owned.group_id, v_owned.id);
  end loop;

  update public.group_members
  set display_name = 'Former member', user_id = null,
      left_at = coalesce(left_at, pg_catalog.clock_timestamp()), role = 'member'
  where user_id = v_uid;

  update public.groups set created_by = null where created_by = v_uid;
  delete from private.join_attempts where user_id = v_uid;
  delete from public.profiles where id = v_uid;
end;
$$;

-- --------------------------------------------------------------------- grants
revoke execute on function
  public.create_group(uuid, text, text, text[], uuid, uuid[]),
  public.join_group(text, uuid),
  public.claim_placeholder(uuid),
  public.add_placeholder(uuid, text, uuid),
  public.regenerate_join_code(uuid),
  public.leave_group(uuid),
  public.upsert_expense(jsonb, jsonb),
  public.delete_expense(uuid),
  public.record_settlement(jsonb),
  public.delete_settlement(uuid),
  public.delete_my_account()
  from public, anon;

grant execute on function
  public.create_group(uuid, text, text, text[], uuid, uuid[]),
  public.join_group(text, uuid),
  public.claim_placeholder(uuid),
  public.add_placeholder(uuid, text, uuid),
  public.regenerate_join_code(uuid),
  public.leave_group(uuid),
  public.upsert_expense(jsonb, jsonb),
  public.delete_expense(uuid),
  public.record_settlement(jsonb),
  public.delete_settlement(uuid),
  public.delete_my_account()
  to authenticated;
