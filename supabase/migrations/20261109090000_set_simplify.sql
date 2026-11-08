-- Owner-only toggle for groups.simplify_debts. The table has no UPDATE grant
-- for clients (see 20261108100100_rls.sql), so this RPC is the only way in.
-- Idempotent: setting the current value is a no-op write.

create or replace function public.set_simplify_debts(p_group_id uuid, p_value boolean)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if p_value is null then raise exception 'invalid_value' using errcode = '22023'; end if;
  if not exists (select 1 from public.group_members m
                 where m.group_id = p_group_id and m.user_id = v_uid
                   and m.left_at is null and m.role = 'owner') then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  update public.groups set simplify_debts = p_value
  where id = p_group_id and simplify_debts is distinct from p_value;
end;
$$;

revoke execute on function public.set_simplify_debts(uuid, boolean) from public, anon;
grant execute on function public.set_simplify_debts(uuid, boolean) to authenticated;
