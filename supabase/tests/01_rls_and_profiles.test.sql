begin;
select plan(20);

-- Users. The signup trigger should create the profiles.
insert into auth.users (id, email, raw_user_meta_data) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'alice@example.com', '{"full_name":"Alice A"}'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'bob@example.com', '{"name":"Bob B"}'),
  ('cccccccc-0000-0000-0000-000000000003', 'carol.c@example.com', '{}');

select is((select display_name from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  'Alice A', 'profile uses full_name');
select is((select display_name from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000002'),
  'Bob B', 'profile falls back to name');
select is((select display_name from public.profiles where id = 'cccccccc-0000-0000-0000-000000000003'),
  'carol.c', 'profile falls back to email local part');

-- Alice creates a group with an expense.
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;

select lives_ok($$select public.create_group('11111111-0000-0000-0000-000000000001', 'Trip', 'PKR',
  array['Dan'], '11111111-1111-0000-0000-000000000001', array['11111111-2222-0000-0000-000000000001']::uuid[])$$,
  'alice creates a group');
select lives_ok($$select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":1000,
    "occurred_at":"2026-11-01T10:00:00Z","split_mode":"equal"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000001","owed_minor":500},
    {"member_id":"11111111-2222-0000-0000-000000000001","owed_minor":500}]'::jsonb)$$,
  'alice adds an expense');

select is((select count(*)::int from public.groups), 1, 'alice sees her group');
select is((select count(*)::int from public.group_members), 2, 'alice sees both members (no 42P17 recursion)');

-- Bob is not a member: sees nothing.
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}', true);

select is((select count(*)::int from public.groups), 0, 'non-member cannot select groups');
select is((select count(*)::int from public.group_members), 0, 'non-member cannot select members');
select is((select count(*)::int from public.group_expenses), 0, 'non-member cannot select expenses');
select is((select count(*)::int from public.expense_shares), 0, 'non-member cannot select shares');
select is((select count(*)::int from public.settlements), 0, 'non-member cannot select settlements');
select is((select count(*)::int from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  0, 'non-member cannot see alice''s profile');
select is((select count(*)::int from public.profiles), 1, 'bob sees only his own profile');

-- No direct writes.
select throws_ok($$insert into public.groups (id, name, currency, join_code)
  values (gen_random_uuid(), 'x', 'PKR', 'ZZZZZZZZZ')$$, '42501', null, 'direct insert into groups denied');
select throws_ok($$update public.group_expenses set amount_minor = 1$$, '42501', null,
  'direct update of expenses denied');

-- Bob joins: now he sees the group, and Alice's profile.
select lives_ok($$
  update public.profiles set display_name = 'Bob B' where id = 'bbbbbbbb-0000-0000-0000-000000000002'$$,
  'own profile update allowed');
reset role;
update public.groups set join_code = 'RLSCODE22' where id = '11111111-0000-0000-0000-000000000001';
set local role authenticated;
select public.join_group('rlscode22');
select is((select count(*)::int from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  1, 'after joining, bob sees alice''s profile');

-- Anon / unauthenticated cannot call RPCs.
set local role anon;
select throws_ok($$select public.create_group(gen_random_uuid(), 'x', 'PKR')$$, '42501', null,
  'anon cannot execute create_group');
select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
set local role authenticated;
select throws_ok($$select public.create_group(gen_random_uuid(), 'x', 'PKR')$$, '28000', 'not_authenticated',
  'authenticated role without a uid is rejected');

select * from finish();
rollback;
