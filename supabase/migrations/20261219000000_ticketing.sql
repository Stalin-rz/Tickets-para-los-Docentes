create sequence if not exists public.support_ticket_number_seq;

create table if not exists public.admin_allowlist (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique check (email = lower(email))
);

insert into public.admin_allowlist (user_id, email)
select id, lower(email)
from auth.users
where lower(email) = 'jonathan.cunuhay0041@utc.edu.ec'
on conflict (user_id) do update set email = excluded.email;

create or replace function public.is_ticket_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.admin_allowlist as allowlist
    join auth.users as auth_user on auth_user.id = allowlist.user_id
    where allowlist.user_id = auth.uid()
      and allowlist.email = lower(auth_user.email)
      and auth_user.email_confirmed_at is not null
  );
$$;

revoke all on function public.is_ticket_admin() from public, anon;
grant execute on function public.is_ticket_admin() to authenticated;

create table if not exists public.ticket_submission_limits (
  email_hash text primary key check (email_hash ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz not null,
  request_count integer not null check (request_count > 0)
);

alter table public.ticket_submission_limits enable row level security;
revoke all on public.ticket_submission_limits from public, anon, authenticated;

create or replace function public.consume_ticket_submission_limit(p_email_hash text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_request_count integer;
begin
  if p_email_hash !~ '^[0-9a-f]{64}$' then
    return false;
  end if;

  delete from public.ticket_submission_limits
  where window_started_at < now() - interval '24 hours';

  insert into public.ticket_submission_limits as limits (email_hash, window_started_at, request_count)
  values (p_email_hash, now(), 1)
  on conflict (email_hash) do update
  set
    window_started_at = case
      when limits.window_started_at <= now() - interval '10 minutes' then now()
      else limits.window_started_at
    end,
    request_count = case
      when limits.window_started_at <= now() - interval '10 minutes' then 1
      else limits.request_count + 1
    end
  returning request_count into current_request_count;

  return current_request_count <= 3;
end;
$$;

revoke all on function public.consume_ticket_submission_limit(text) from public, anon, authenticated;
grant execute on function public.consume_ticket_submission_limit(text) to service_role;

create table if not exists public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  ticket_number text not null unique default (
    'TIC-' ||
    to_char(now() at time zone 'UTC', 'YYYY') ||
    '-' ||
    nextval('public.support_ticket_number_seq')::text
  ),
  name text not null check (char_length(name) between 1 and 100),
  contact_email text not null check (char_length(contact_email) <= 254),
  school text not null check (char_length(school) between 1 and 150),
  institutional_email text not null check (
    char_length(institutional_email) between 3 and 254
    and institutional_email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
  ),
  service text not null check (
    service in (
      'Correo institucional',
      'AMIE',
      'SIEE',
      'Equipo o conectividad',
      'Otro servicio TIC'
    )
  ),
  description text not null check (char_length(description) between 10 and 1500),
  status text not null default 'pending' check (
    status in ('pending', 'in_progress', 'resolved')
  ),
  resolution_notes text not null default '' check (char_length(resolution_notes) <= 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.set_ticket_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists set_support_tickets_updated_at on public.support_tickets;
create trigger set_support_tickets_updated_at
before update on public.support_tickets
for each row
execute function public.set_ticket_updated_at();

alter table public.admin_allowlist enable row level security;
alter table public.support_tickets enable row level security;

revoke all on public.admin_allowlist from anon, authenticated;
revoke all on public.support_tickets from anon, authenticated;
grant select on public.support_tickets to authenticated;
grant update (status, resolution_notes) on public.support_tickets to authenticated;
grant select, insert on public.support_tickets to service_role;
grant usage, select on sequence public.support_ticket_number_seq to service_role;

drop policy if exists "Ticket admins can read tickets" on public.support_tickets;
create policy "Ticket admins can read tickets"
on public.support_tickets
for select
to authenticated
using (public.is_ticket_admin());

drop policy if exists "Ticket admins can update tickets" on public.support_tickets;
create policy "Ticket admins can update tickets"
on public.support_tickets
for update
to authenticated
using (public.is_ticket_admin())
with check (public.is_ticket_admin());

insert into storage.buckets (id, name, public)
values ('site-files', 'site-files', true)
on conflict (id) do update set public = excluded.public;

drop policy if exists "Public can read site files" on storage.objects;
create policy "Public can read site files"
on storage.objects
for select
to anon, authenticated
using (bucket_id = 'site-files');

drop policy if exists "Ticket admins can manage site files" on storage.objects;
create policy "Ticket admins can manage site files"
on storage.objects
for all
to authenticated
using (bucket_id = 'site-files' and public.is_ticket_admin())
with check (bucket_id = 'site-files' and public.is_ticket_admin());
