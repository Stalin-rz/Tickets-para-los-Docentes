alter table public.support_tickets
  add column if not exists admin_response text not null default ''
  check (char_length(admin_response) <= 2000);

grant update (admin_response) on public.support_tickets to authenticated;
