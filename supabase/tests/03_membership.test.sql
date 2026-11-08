begin;
select plan(23);

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'alice@example.com'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'bob@example.com'),
  ('cccccccc-0000-0000-0000-000000000003', 'carol@example.com');

select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;

-- Alice: owner (m1) + placeholders Dan (m2), Erin (m3).
select public.create_group('11111111-0000-0000-0000-000000000001', 'G1', 'PKR',
  array['Dan','Erin'], '11111111-1111-0000-0000-000000000001',
  array['11111111-2222-0000-0000-000000000001','11111111-3333-0000-0000-000000000001']::uuid[]);

-- create_group is idempotent for its creator, conflicts for others.
select is((select public.create_group('11111111-0000-0000-0000-000000000001', 'G1', 'PKR')
  -> 'members' -> 0 ->> 'id'), '11111111-1111-0000-0000-000000000001', 'create_group retry returns existing group');
select is((select count(*)::int from public.group_members), 3, 'retry did not duplicate members');
select matches((select join_code from public.groups), '^[A-HJ-NP-Z2-9]{9}$', 'join code format');

reset role;
update public.groups set join_code = 'JOINCODE2' where id = '11111111-0000-0000-0000-000000000001';

-- Bob: unknown code returns NULL; correct code (any case) joins; rejoin is a no-op.
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;

select is(public.join_group('NOPE12345'), null, 'unknown code returns null');
select is((public.join_group(' joincode2 ') -> 'group' ->> 'id'), '11111111-0000-0000-0000-000000000001',
  'join is case/space-insensitive');
select is(jsonb_array_length(public.join_group('JOINCODE2') -> 'placeholders'), 2,
  'second join returns the group again with placeholders');
select is((select count(*)::int from public.group_members where user_id = 'bbbbbbbb-0000-0000-0000-000000000002'),
  1, 'rejoin did not create a second membership');

-- Non-owner cannot regenerate; owner can.
select throws_ok($$select public.regenerate_join_code('11111111-0000-0000-0000-000000000001')$$,
  '42501', 'not_owner', 'non-owner cannot regenerate the join code');

-- claim_placeholder
select lives_ok($$select public.claim_placeholder('11111111-2222-0000-0000-000000000001')$$, 'bob claims Dan');
select is((select user_id from public.group_members where id = '11111111-2222-0000-0000-000000000001'),
  'bbbbbbbb-0000-0000-0000-000000000002'::uuid, 'placeholder is bound to bob');
select is((select count(*)::int from public.group_members where user_id = 'bbbbbbbb-0000-0000-0000-000000000002'),
  1, 'bob''s empty membership row was removed');
select lives_ok($$select public.claim_placeholder('11111111-2222-0000-0000-000000000001')$$,
  'repeating the same claim is idempotent');

-- Carol joins and tries to claim Dan (already claimed).
select set_config('request.jwt.claims',
  '{"sub":"cccccccc-0000-0000-0000-000000000003","role":"authenticated"}', true);
select public.join_group('JOINCODE2');
select throws_ok($$select public.claim_placeholder('11111111-2222-0000-0000-000000000001')$$,
  '23505', 'already_claimed', 'claiming an already-claimed member raises');

-- Rate limit: 10 bad guesses return null, the 11th is refused.
select set_config('request.jwt.claims',
  '{"sub":"cccccccc-0000-0000-0000-000000000003","role":"authenticated"}', true);
select is((select count(public.join_group('BADCODE' || g::text))::int from generate_series(10, 19) g), 0,
  '10 bad guesses return null');
select throws_ok($$select public.join_group('BADCODE99')$$, 'PT429', 'rate_limited',
  'the 11th failed attempt is rate limited');
select throws_ok($$select public.join_group('JOINCODE2')$$, 'PT429', 'rate_limited',
  'even a correct code is refused while rate limited');

-- Balances: alice pays 1000 split alice/bob -> bob owes 500.
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
select public.upsert_expense(
  '{"id":"22222222-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "paid_by_member_id":"11111111-1111-0000-0000-000000000001","amount_minor":1000,
    "occurred_at":"2026-11-01T10:00:00Z","split_mode":"equal"}'::jsonb,
  '[{"member_id":"11111111-1111-0000-0000-000000000001","owed_minor":500},
    {"member_id":"11111111-2222-0000-0000-000000000001","owed_minor":500}]'::jsonb);

select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}', true);
select throws_ok($$select public.leave_group('11111111-0000-0000-0000-000000000001')$$,
  'PT409', 'balance_not_settled', 'leaving with a non-zero balance raises');

select lives_ok($$select public.record_settlement(
  '{"id":"33333333-0000-0000-0000-000000000001","group_id":"11111111-0000-0000-0000-000000000001",
    "from_member_id":"11111111-2222-0000-0000-000000000001","to_member_id":"11111111-1111-0000-0000-000000000001",
    "amount_minor":500,"occurred_at":"2026-11-02T10:00:00Z"}'::jsonb)$$, 'bob settles up');
select lives_ok($$select public.leave_group('11111111-0000-0000-0000-000000000001')$$, 'bob can leave once settled');
select is((select count(*)::int from public.groups), 0, 'a member who left loses read access');

-- Alice deletes her account: memberships anonymised, profile gone.
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
select public.delete_my_account();
reset role;
select is((select display_name from public.group_members where id = '11111111-1111-0000-0000-000000000001'),
  'Former member', 'account deletion anonymises the member row');
select is((select count(*)::int from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  0, 'account deletion removes the profile');
select is((select user_id from public.group_members where id = '11111111-1111-0000-0000-000000000001'),
  null, 'anonymised member has no user_id');

select * from finish();
rollback;
