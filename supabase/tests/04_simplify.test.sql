begin;
select plan(6);

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'alice@example.com'),
  ('bbbbbbbb-0000-0000-0000-000000000002', 'bob@example.com');

select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;

select public.create_group('11111111-0000-0000-0000-000000000009', 'G', 'PKR');

select is((select simplify_debts from public.groups where id = '11111111-0000-0000-0000-000000000009'), false, 'defaults to off');
select lives_ok($$select public.set_simplify_debts('11111111-0000-0000-0000-000000000009', true)$$,
  'owner can turn it on');
select is((select simplify_debts from public.groups where id = '11111111-0000-0000-0000-000000000009'), true, 'value stored');
select lives_ok($$select public.set_simplify_debts('11111111-0000-0000-0000-000000000009', true)$$,
  'repeating is idempotent');

reset role;
update public.groups set join_code = 'SIMPLIFY2' where id = '11111111-0000-0000-0000-000000000009';
select set_config('request.jwt.claims',
  '{"sub":"bbbbbbbb-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
select public.join_group('SIMPLIFY2');

select throws_ok($$select public.set_simplify_debts('11111111-0000-0000-0000-000000000009', false)$$,
  '42501', 'not_owner', 'a plain member cannot change it');

reset role;
select is((select simplify_debts from public.groups where id = '11111111-0000-0000-0000-000000000009'), true, 'member attempt left it unchanged');

select * from finish();
rollback;
