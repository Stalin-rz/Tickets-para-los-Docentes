create table if not exists public.admin_access_requests (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique
    check (email = lower(email) and email ~ '^[^[:space:]@]+@educacion[.]gob[.]ec$'),
  requested_at timestamptz not null default now()
);

alter table public.admin_access_requests enable row level security;
revoke all on public.admin_access_requests from public, anon, authenticated;

create table if not exists public.admin_bootstrap_window (
  singleton boolean primary key default true check (singleton),
  opened_at timestamptz not null default now()
);

alter table public.admin_bootstrap_window enable row level security;
revoke all on public.admin_bootstrap_window from public, anon, authenticated;

insert into public.admin_bootstrap_window (singleton)
values (true)
on conflict (singleton) do nothing;

delete from public.admin_allowlist
where email = 'jonathan.cunuhay0041@utc.edu.ec';

create or replace function public.admin_bootstrap_available()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
    select 1
    from public.admin_allowlist as allowlist
    join auth.users as auth_user on auth_user.id = allowlist.user_id
    where allowlist.email = lower(auth_user.email)
      and auth_user.email_confirmed_at is not null
  )
  and exists (
    select 1
    from public.admin_bootstrap_window as bootstrap
    where bootstrap.singleton
      and not exists (
        select 1
        from auth.users as auth_user
        where auth_user.created_at >= bootstrap.opened_at
      )
  );
$$;

revoke all on function public.admin_bootstrap_available() from public;
grant execute on function public.admin_bootstrap_available() to anon, authenticated;

drop function if exists public.request_admin_access();

create function public.request_admin_access()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  requester_email text;
  email_confirmed_at timestamptz;
  requester_created_at timestamptz;
  bootstrap_opened_at timestamptz;
  first_signup_user_id uuid;
begin
  select lower(auth_user.email), auth_user.email_confirmed_at, auth_user.created_at
  into requester_email, email_confirmed_at, requester_created_at
  from auth.users as auth_user
  where auth_user.id = auth.uid();

  if requester_email is null or email_confirmed_at is null then
    raise exception 'A confirmed email account is required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(78124563);

  if not exists (
    select 1
    from public.admin_allowlist as allowlist
    join auth.users as auth_user on auth_user.id = allowlist.user_id
    where allowlist.email = lower(auth_user.email)
      and auth_user.email_confirmed_at is not null
  ) then
    select bootstrap.opened_at
    into bootstrap_opened_at
    from public.admin_bootstrap_window as bootstrap
    where bootstrap.singleton;

    if bootstrap_opened_at is not null then
      select auth_user.id
      into first_signup_user_id
      from auth.users as auth_user
      where auth_user.created_at >= bootstrap_opened_at
      order by auth_user.created_at, auth_user.id
      limit 1;

      if requester_created_at >= bootstrap_opened_at
        and first_signup_user_id = auth.uid()
      then
        insert into public.admin_allowlist (user_id, email)
        values (auth.uid(), requester_email)
        on conflict (user_id) do update set email = excluded.email;

        return 'approved';
      end if;
    end if;
  end if;

  if requester_email !~ '^[^[:space:]@]+@educacion[.]gob[.]ec$' then
    return 'ineligible';
  end if;

  insert into public.admin_access_requests (user_id, email)
  values (auth.uid(), requester_email)
  on conflict (user_id) do update set email = excluded.email;

  return 'pending';
end;
$$;

revoke all on function public.request_admin_access() from public, anon;
grant execute on function public.request_admin_access() to authenticated;

create or replace function public.list_admin_access_requests()
returns table (user_id uuid, email text, requested_at timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_ticket_admin() then
    raise exception 'Administrator access is required';
  end if;

  return query
  select requests.user_id, requests.email, requests.requested_at
  from public.admin_access_requests as requests
  order by requests.requested_at;
end;
$$;

revoke all on function public.list_admin_access_requests() from public, anon;
grant execute on function public.list_admin_access_requests() to authenticated;

create or replace function public.decide_admin_access_request(
  p_user_id uuid,
  p_approve boolean
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  requested_email text;
begin
  if not public.is_ticket_admin() then
    raise exception 'Administrator access is required';
  end if;

  select requests.email
  into requested_email
  from public.admin_access_requests as requests
  where requests.user_id = p_user_id
  for update;

  if requested_email is null then
    return false;
  end if;

  if p_approve then
    if not exists (
      select 1
      from auth.users as auth_user
      where auth_user.id = p_user_id
        and lower(auth_user.email) = requested_email
        and auth_user.email_confirmed_at is not null
        and lower(auth_user.email) ~ '^[^[:space:]@]+@educacion[.]gob[.]ec$'
    ) then
      raise exception 'The account email must remain confirmed and within the approved domain';
    end if;

    insert into public.admin_allowlist (user_id, email)
    values (p_user_id, requested_email)
    on conflict (user_id) do update set email = excluded.email;
  end if;

  delete from public.admin_access_requests as requests
  where requests.user_id = p_user_id;

  return true;
end;
$$;

revoke all on function public.decide_admin_access_request(uuid, boolean) from public, anon;
grant execute on function public.decide_admin_access_request(uuid, boolean) to authenticated;
