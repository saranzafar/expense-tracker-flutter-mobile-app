-- Error and warning reports sent by the app (2.1.0+).
--
-- Insert-only from the client: anon and signed-in users can add rows but
-- never read, change or delete any, so one install cannot see another's
-- reports. Rows carry no account id, amounts, names or emails; an install is
-- a random id generated on the phone. Read them in the dashboard (service
-- role). Rows older than 90 days are removed by purge_app_logs().

create table public.app_logs (
  id uuid primary key default gen_random_uuid(),
  received_at timestamptz not null default now(),
  occurred_at timestamptz not null,
  install_id text not null check (length(install_id) between 8 and 64),
  app_version text not null check (length(app_version) <= 32),
  build_number int,
  os text not null check (length(os) <= 64),
  device text check (length(device) <= 128),
  level text not null check (level in ('error', 'warning')),
  source text not null check (length(source) <= 64),
  message text not null check (length(message) <= 2000),
  stack text check (length(stack) <= 8000),
  count int not null default 1 check (count between 1 and 10000)
);

create index app_logs_received_at_idx on public.app_logs (received_at desc);
create index app_logs_source_idx on public.app_logs (source, received_at desc);

alter table public.app_logs enable row level security;

revoke all on public.app_logs from anon, authenticated;
grant insert on public.app_logs to anon, authenticated;

create policy "clients insert reports"
  on public.app_logs for insert
  to anon, authenticated
  with check (true);

create or replace function public.purge_app_logs()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.app_logs where received_at < now() - interval '90 days';
$$;

revoke all on function public.purge_app_logs() from public, anon, authenticated;
