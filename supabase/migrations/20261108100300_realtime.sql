-- Client subscribes per group with filter group_id=eq.<id> (groups: id=eq.<id>).
-- Soft deletes arrive as UPDATEs, which RLS filters per subscriber. Hard
-- DELETE events are not RLS-filtered, which is why nothing is hard-deleted.
alter publication supabase_realtime
  add table public.group_expenses, public.expense_shares,
            public.settlements, public.group_members, public.groups;
