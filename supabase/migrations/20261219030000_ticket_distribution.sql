alter table public.support_tickets
  alter column status set default 'new';

alter table public.support_tickets
  drop constraint if exists support_tickets_status_check;

alter table public.support_tickets
  add constraint support_tickets_status_check
  check (status in ('new', 'pending', 'in_progress', 'resolved'));

alter table public.support_tickets
  add column if not exists assigned_admin_id uuid
    references public.admin_allowlist(user_id) on delete set null,
  add column if not exists assigned_admin_email text;

create index if not exists support_tickets_assignee_status_created_idx
  on public.support_tickets (assigned_admin_id, status, created_at desc);

with eligible_admins as (
  select
    allowlist.user_id,
    allowlist.email,
    row_number() over (order by allowlist.user_id) as admin_number,
    count(*) over () as admin_count
  from public.admin_allowlist as allowlist
  join auth.users as auth_user on auth_user.id = allowlist.user_id
  where allowlist.email = lower(auth_user.email)
    and auth_user.email_confirmed_at is not null
),
unassigned_tickets as (
  select
    ticket.id,
    row_number() over (order by ticket.created_at, ticket.id) as ticket_number
  from public.support_tickets as ticket
  where ticket.assigned_admin_id is null
)
update public.support_tickets as ticket
set
  assigned_admin_id = admin.user_id,
  assigned_admin_email = admin.email
from unassigned_tickets as queued
join eligible_admins as admin
  on admin.admin_number = ((queued.ticket_number - 1) % admin.admin_count) + 1
where ticket.id = queued.id;

create or replace function public.assign_ticket_to_admin()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  candidate_user_id uuid;
  candidate_email text;
begin
  if new.assigned_admin_id is not null then
    if tg_op = 'INSERT' then
      select allowlist.email
      into candidate_email
      from public.admin_allowlist as allowlist
      where allowlist.user_id = new.assigned_admin_id;
      new.assigned_admin_email := candidate_email;
    elsif new.assigned_admin_id is distinct from old.assigned_admin_id then
      select allowlist.email
      into candidate_email
      from public.admin_allowlist as allowlist
      where allowlist.user_id = new.assigned_admin_id;
      new.assigned_admin_email := candidate_email;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE'
    and auth.uid() is not null
    and exists (
      select 1
      from public.admin_allowlist as allowlist
      join auth.users as auth_user on auth_user.id = allowlist.user_id
      where allowlist.user_id = auth.uid()
        and allowlist.email = lower(auth_user.email)
        and auth_user.email_confirmed_at is not null
    )
  then
    candidate_user_id := auth.uid();
  else
    perform pg_catalog.pg_advisory_xact_lock(78124564);

    select allowlist.user_id, allowlist.email
    into candidate_user_id, candidate_email
    from public.admin_allowlist as allowlist
    join auth.users as auth_user on auth_user.id = allowlist.user_id
    where allowlist.email = lower(auth_user.email)
      and auth_user.email_confirmed_at is not null
    order by (
      select count(*)
      from public.support_tickets as active_ticket
      where active_ticket.assigned_admin_id = allowlist.user_id
        and active_ticket.status in ('new', 'pending', 'in_progress')
    ), allowlist.user_id
    limit 1;
  end if;

  if candidate_user_id is not null then
    new.assigned_admin_id := candidate_user_id;
    if candidate_email is null then
      select allowlist.email
      into candidate_email
      from public.admin_allowlist as allowlist
      where allowlist.user_id = candidate_user_id;
    end if;
    new.assigned_admin_email := candidate_email;
  else
    new.assigned_admin_email := null;
  end if;

  return new;
end;
$$;

revoke all on function public.assign_ticket_to_admin() from public, anon, authenticated;

drop trigger if exists assign_support_ticket_to_admin on public.support_tickets;
create trigger assign_support_ticket_to_admin
before insert or update on public.support_tickets
for each row
execute function public.assign_ticket_to_admin();

create or replace function public.assign_unassigned_tickets()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  queued_ticket record;
  candidate_user_id uuid;
  candidate_email text;
begin
  perform pg_catalog.pg_advisory_xact_lock(78124564);

  for queued_ticket in
    select ticket.id
    from public.support_tickets as ticket
    where ticket.assigned_admin_id is null
    order by ticket.created_at, ticket.id
    for update
  loop
    select allowlist.user_id, allowlist.email
    into candidate_user_id, candidate_email
    from public.admin_allowlist as allowlist
    join auth.users as auth_user on auth_user.id = allowlist.user_id
    where allowlist.email = lower(auth_user.email)
      and auth_user.email_confirmed_at is not null
    order by (
      select count(*)
      from public.support_tickets as active_ticket
      where active_ticket.assigned_admin_id = allowlist.user_id
        and active_ticket.status in ('new', 'pending', 'in_progress')
    ), allowlist.user_id
    limit 1;

    exit when candidate_user_id is null;

    update public.support_tickets
    set
      assigned_admin_id = candidate_user_id,
      assigned_admin_email = candidate_email
    where id = queued_ticket.id;
  end loop;

  return new;
end;
$$;

revoke all on function public.assign_unassigned_tickets() from public, anon, authenticated;

drop trigger if exists assign_unassigned_tickets_to_admins on public.admin_allowlist;
create trigger assign_unassigned_tickets_to_admins
after insert on public.admin_allowlist
for each row
execute function public.assign_unassigned_tickets();

drop policy if exists "Ticket admins can read tickets" on public.support_tickets;
create policy "Ticket admins can read tickets"
on public.support_tickets
for select
to authenticated
using (
  public.is_ticket_admin()
  and (assigned_admin_id = auth.uid() or assigned_admin_id is null)
);

drop policy if exists "Ticket admins can update tickets" on public.support_tickets;
create policy "Ticket admins can update tickets"
on public.support_tickets
for update
to authenticated
using (
  public.is_ticket_admin()
  and (assigned_admin_id = auth.uid() or assigned_admin_id is null)
)
with check (
  public.is_ticket_admin()
  and assigned_admin_id = auth.uid()
);
