-- RLS is the read boundary. Group tables have NO write policies: every write
-- goes through the security-definer RPCs in the next migration.

-- Membership check. SECURITY DEFINER so the lookup into group_members bypasses
-- group_members' own RLS: a policy on group_members that queried group_members
-- would recurse (42P17).
create or replace function private.is_member(gid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid
      and m.user_id = (select auth.uid())
      and m.left_at is null
  );
$$;

-- True when `uid` is a member of any group the caller is actively in.
create or replace function private.shares_group_with(uid uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.group_members me
    join public.group_members other on other.group_id = me.group_id
    where me.user_id = (select auth.uid()) and me.left_at is null
      and other.user_id = uid
  );
$$;

revoke execute on function private.is_member(uuid), private.shares_group_with(uuid)
  from public, anon;
grant execute on function private.is_member(uuid), private.shares_group_with(uuid)
  to authenticated;

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.group_expenses enable row level security;
alter table public.expense_shares enable row level security;
alter table public.settlements enable row level security;

-- Belt and braces: even without a policy, remove the table privileges.
revoke all on public.profiles, public.groups, public.group_members,
  public.group_expenses, public.expense_shares, public.settlements from anon;
revoke insert, update, delete, truncate on public.groups, public.group_members,
  public.group_expenses, public.expense_shares, public.settlements from authenticated;

create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or (select private.shares_group_with(id)));
create policy profiles_insert on public.profiles for insert to authenticated
  with check (id = (select auth.uid()));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy profiles_delete on public.profiles for delete to authenticated
  using (id = (select auth.uid()));

create policy groups_select on public.groups for select to authenticated
  using ((select private.is_member(id)));
create policy group_members_select on public.group_members for select to authenticated
  using ((select private.is_member(group_id)));
create policy group_expenses_select on public.group_expenses for select to authenticated
  using ((select private.is_member(group_id)));
create policy expense_shares_select on public.expense_shares for select to authenticated
  using ((select private.is_member(group_id)));
create policy settlements_select on public.settlements for select to authenticated
  using ((select private.is_member(group_id)));
