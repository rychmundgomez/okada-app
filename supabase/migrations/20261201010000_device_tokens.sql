-- =====================================================================
-- OKADA: push notification device tokens
-- Run AFTER 20261201000000_ride_flow.sql
-- Clients never touch the table directly; they call the two functions.
-- The notify Edge Function reads it with the service role.
-- =====================================================================

create table public.device_tokens (
  token      text primary key,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  platform   text not null default 'android',
  updated_at timestamptz not null default now()
);
create index on public.device_tokens (user_id);

alter table public.device_tokens enable row level security;  -- no policies on purpose
revoke all on public.device_tokens from anon, authenticated;

-- A phone token always belongs to whoever signed in last on that phone.
create or replace function public.register_device_token(p_token text, p_platform text default 'android')
returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if p_token is null or length(p_token) < 20 then raise exception 'Invalid token'; end if;
  insert into public.device_tokens (token, user_id, platform)
  values (p_token, auth.uid(), coalesce(p_platform, 'android'))
  on conflict (token) do update
    set user_id = auth.uid(), platform = excluded.platform, updated_at = now();
end $$;

create or replace function public.remove_device_token(p_token text)
returns void
language sql security definer set search_path = public as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid();
$$;

revoke all on function public.register_device_token(text, text) from public, anon;
revoke all on function public.remove_device_token(text)          from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;
grant execute on function public.remove_device_token(text)          to authenticated;
