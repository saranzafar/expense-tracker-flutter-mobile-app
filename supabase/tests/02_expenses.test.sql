begin;
select plan(16);

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'alice@example.com'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'bob@example.com'),
  ('cccccccc-0000-0000-0000-000000000003', 'carol@example.com');

select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;

-- G1: alice (owner, m1) + placeholder Dan (m2). G2: carol only.
select public.create_group('11111111-0000-0000-0000-000000000001', 'G1', 'PKR',
  array['Dan'], '11111111-1111-0000-0000-000000000001', array['11111111-2222-0000-0000-000000000001']::uuid[]);

select set_config('request.jwt.claims',
  '{"sub":"cccccccc-0000-0000-0000-000000000003","role":"authenticated"}', true);
select public.create_group('11111111-0000-0000-0000-000000000002', 'G2', 'PKR',
  '{}', '11111111-1111-0000-0000-000000000003');

select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Shares summing to amount - 1.
select throws_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":1000,
    "occurred_at":"2026-11-01T10:00:00Z","split_mode":"equal"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000001","owed_minor":500},
    {"member_id":"11111111-2222-0000-0000-000000000001","owed_minor":499}]'::jsonb)$$,
  '22023', 'shares_sum_mismatch', 'shares summing to amount - 1 are rejected');

select throws_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":1000,
    "occurred_at":"2026-11-01T10:00:00Z","split_mode":"equal"}'::jsonb, '[]'::jsonb)$$,
  '22023', 'empty_shares', 'empty share list is rejected');

select is((select count(*)::int from public.group_expenses), 0, 'rejected calls left nothing behind');

-- Idempotent upsert; shares replaced, not appended.
select lives_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":1000,
    "description":"Dinner","occurred_at":"2026-11-01T10:00:00Z","split_mode":"equal"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000001","owed_minor":500},
    {"member_id":"11111111-2222-0000-0000-000000000001","owed_minor":500}]'::jsonb)$$, 'first upsert');
select lives_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":1000,
    "description":"Dinner","occurred_at":"2026-11-01T10:00:00Z","split_mode":"equal"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000001","owed_minor":500},
    {"member_id":"11111111-2222-0000-0000-000000000001","owed_minor":500}]'::jsonb)$$, 'same payload twice');
select is((select count(*)::int from public.group_expenses), 1, 'still one expense');
select is((select count(*)::int from public.expense_shares), 2, 'still two shares');

select lives_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":900,
    "description":"Dinner (edited)","occurred_at":"2026-11-01T10:00:00Z","split_mode":"exact"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000001","owed_minor":900}]'::jsonb)$$, 'edit with a new share set');
select is((select count(*)::int from public.expense_shares), 1, 'shares were replaced, not appended');
select is((select group_id from public.expense_shares limit 1),
  '11111111-0000-0000-0000-000000000001'::uuid, 'share carries the denormalised group_id');

-- Member of another group as payer / share.
select throws_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000002","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":100,
    "occurred_at":"2026-11-01T10:00:00Z","split_mode":"exact"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000003","owed_minor":100}]'::jsonb)$$,
  '22023', 'member_not_in_group', 'share for a member of another group is rejected');

-- Non-member caller (alice into carol's group).
select throws_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000003","group_id":"11111111-0000-0000-0000-000000000002",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000003","amount_minor":100,
    "occurred_at":"2026-11-01T10:00:00Z","split_mode":"exact"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000003","owed_minor":100}]'::jsonb)$$,
  '42501', 'not_a_member', 'non-member caller is rejected');

-- Delete is a soft delete and idempotent; non-members cannot delete.
select lives_ok($$select public.delete_expense('22222222-0000-0000-0000-000000000001')$$, 'soft delete');
select isnt((select deleted_at from public.group_expenses where id = '22222222-0000-0000-0000-000000000001'),
  null, 'deleted_at is set and the row remains');

select set_config('request.jwt.claims',
  '{"sub":"cccccccc-0000-0000-0000-000000000003","role":"authenticated"}', true);
select throws_ok($$select public.delete_expense('22222222-0000-0000-0000-000000000001')$$,
  '42501', 'not_a_member', 'non-member cannot delete an expense');

select throws_ok($$select public.record_settlement(
  '{"id":"33333333-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000002",
    "from_member_id":"11111111-1111-0000-0000-000000000003","to_member_id":"11111111-1111-0000-0000-000000000001",
    "amount_minor":10,"occurred_at":"2026-11-02T10:00:00Z"}'::jsonb)$$,
  '22023', 'member_not_in_group', 'settlement with a member from another group is rejected');

select * from finish();
rollback;
