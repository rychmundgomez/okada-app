-- =====================================================================
-- OKADA: ride-flow additions
-- Run AFTER 20261021200000_init_schema.sql
--   1. Plain lat/lng columns so the apps never parse PostGIS output
--   2. Rider can read payments of their own rides
--   3. rider_confirm_payment(): rider confirms cash / Mobile Money received
--   4. Realtime for payments
--
-- NOTE: payments here are CONFIRMED BY THE RIDER (cash or MoMo sent
-- directly). Automatic in-app Mobile Money collection needs a payment
-- provider account and a server-side webhook; it is a later step.
-- =====================================================================

-- ---------- 1. lat/lng columns ---------------------------------------
alter table public.rides
  add column pickup_lat  double precision,
  add column pickup_lng  double precision,
  add column dropoff_lat double precision,
  add column dropoff_lng double precision;

alter table public.rider_locations
  add column lat double precision,
  add column lng double precision;

create or replace function public.set_ride_coords()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  new.pickup_lat  := ST_Y(new.pickup_location::geometry);
  new.pickup_lng  := ST_X(new.pickup_location::geometry);
  new.dropoff_lat := ST_Y(new.dropoff_location::geometry);
  new.dropoff_lng := ST_X(new.dropoff_location::geometry);
  return new;
end $$;
create trigger trg_rides_coords before insert on public.rides
  for each row execute function public.set_ride_coords();

create or replace function public.set_location_coords()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  new.lat := ST_Y(new.location::geometry);
  new.lng := ST_X(new.location::geometry);
  return new;
end $$;
create trigger trg_locations_coords before insert or update on public.rider_locations
  for each row execute function public.set_location_coords();

-- backfill rows created before this migration
update public.rides set
  pickup_lat  = extensions.ST_Y(pickup_location::extensions.geometry),
  pickup_lng  = extensions.ST_X(pickup_location::extensions.geometry),
  dropoff_lat = extensions.ST_Y(dropoff_location::extensions.geometry),
  dropoff_lng = extensions.ST_X(dropoff_location::extensions.geometry)
where pickup_lat is null;

update public.rider_locations set
  lat = extensions.ST_Y(location::extensions.geometry),
  lng = extensions.ST_X(location::extensions.geometry)
where lat is null;

-- ---------- 2 + 3. Payments ------------------------------------------
create policy payments_select_rider on public.payments for select to authenticated
  using (exists (select 1 from public.rides r where r.id = payments.ride_id and r.rider_id = auth.uid()));

create unique index payments_one_paid_per_ride on public.payments (ride_id) where status = 'paid';

-- p_method: 'cash' or 'mobile_money' (stored in payments.provider)
create or replace function public.rider_confirm_payment(p_ride_id uuid, p_method text)
returns public.payments
language plpgsql security definer set search_path = public as $$
declare
  r public.rides;
  p public.payments;
begin
  if p_method not in ('cash', 'mobile_money') then
    raise exception 'Invalid payment method';
  end if;

  select * into r from public.rides where id = p_ride_id for update;
  if not found or r.rider_id is distinct from auth.uid() then
    raise exception 'Not allowed';
  end if;
  if r.status <> 'completed' then
    raise exception 'Ride is not completed';
  end if;

  select * into p from public.payments where ride_id = p_ride_id and status = 'paid';
  if found then return p; end if;

  insert into public.payments (ride_id, customer_id, amount, provider, status, paid_at)
  values (r.id, r.customer_id, r.fare_final, p_method, 'paid', now())
  returning * into p;

  perform public.log_audit('payment_confirmed', 'payments', p.id,
                           jsonb_build_object('method', p_method, 'amount', r.fare_final));
  return p;
end $$;

revoke all on function public.rider_confirm_payment(uuid, text) from public, anon;
grant execute on function public.rider_confirm_payment(uuid, text) to authenticated;

-- ---------- 4. Realtime ----------------------------------------------
alter publication supabase_realtime add table public.payments;
