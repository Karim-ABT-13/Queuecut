-- QueueCut SaaS schema v2
-- Production-oriented: roles, RLS, transactional RPCs, opening hours, stats, plans
-- Run in Supabase SQL Editor. Never expose service_role in the frontend.

create extension if not exists pgcrypto;

do $$ begin
  create type public.app_role as enum ('customer','barber','admin');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.ticket_status as enum ('waiting','serving','done','cancelled','no_show');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.shop_plan as enum ('free','starter','pro');
exception when duplicate_object then null; end $$;

-- Profiles
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check (char_length(full_name) between 1 and 80),
  phone text,
  role public.app_role not null default 'customer',
  created_at timestamptz not null default now()
);

-- Shops
create table if not exists public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references public.profiles(id) on delete restrict,
  name text not null check (char_length(name) between 2 and 100),
  city text not null check (char_length(city) between 2 and 80),
  address text not null default '',
  phone text default '',
  is_active boolean not null default true,
  is_open boolean not null default true,
  plan public.shop_plan not null default 'free',
  plan_expires_at timestamptz,
  -- Opening hours: JSON object keys 0-6 (Sun-Sat), values {open:"09:00",close:"19:00"} or null if closed
  opening_hours jsonb not null default '{
    "0": null,
    "1": {"open":"09:00","close":"19:00"},
    "2": {"open":"09:00","close":"19:00"},
    "3": {"open":"09:00","close":"19:00"},
    "4": {"open":"09:00","close":"19:00"},
    "5": {"open":"09:00","close":"19:00"},
    "6": {"open":"09:00","close":"17:00"}
  }'::jsonb,
  timezone text not null default 'Africa/Algiers',
  created_at timestamptz not null default now()
);

-- Services
create table if not exists public.services (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name_ar text not null check (char_length(name_ar) between 1 and 80),
  name_fr text not null check (char_length(name_fr) between 1 and 80),
  price_dzd integer not null check (price_dzd >= 0 and price_dzd <= 1000000),
  duration_minutes integer not null check (duration_minutes between 5 and 240),
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

-- Tickets
create table if not exists public.tickets (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete restrict,
  service_id uuid not null references public.services(id) on delete restrict,
  customer_id uuid references public.profiles(id) on delete restrict,
  customer_name text not null check (char_length(customer_name) between 1 and 80),
  status public.ticket_status not null default 'waiting',
  is_walkin boolean not null default false,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  finished_at timestamptz,
  cancelled_at timestamptz
);

create index if not exists tickets_shop_queue_idx on public.tickets(shop_id, status, created_at);
create index if not exists tickets_customer_idx on public.tickets(customer_id, status);
create index if not exists services_shop_idx on public.services(shop_id, is_active);

-- Auto-create profile on signup
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, phone, role)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''), split_part(new.email,'@',1)),
    nullif(trim(new.raw_user_meta_data->>'phone'),''),
    'customer'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- RLS
alter table public.profiles enable row level security;
alter table public.shops enable row level security;
alter table public.services enable row level security;
alter table public.tickets enable row level security;

-- Profiles policies
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (true);

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles for update to authenticated
  using (id = auth.uid())
  with check (
    id = auth.uid()
    and role = (select role from public.profiles where id = auth.uid())
  );

-- Shops policies
drop policy if exists shops_select_active on public.shops;
create policy shops_select_active on public.shops for select to authenticated
  using (is_active = true or owner_id = auth.uid());

drop policy if exists shops_update_owner on public.shops;
create policy shops_update_owner on public.shops for update to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid());

-- Services policies
drop policy if exists services_select on public.services;
create policy services_select on public.services for select to authenticated
  using (
    is_active = true
    or exists (select 1 from public.shops s where s.id = shop_id and s.owner_id = auth.uid())
  );

drop policy if exists services_insert_owner on public.services;
create policy services_insert_owner on public.services for insert to authenticated
  with check (exists (select 1 from public.shops s where s.id = shop_id and s.owner_id = auth.uid()));

drop policy if exists services_update_owner on public.services;
create policy services_update_owner on public.services for update to authenticated
  using (exists (select 1 from public.shops s where s.id = shop_id and s.owner_id = auth.uid()));

-- Tickets policies
drop policy if exists tickets_select on public.tickets;
create policy tickets_select on public.tickets for select to authenticated
  using (
    customer_id = auth.uid()
    or exists (select 1 from public.shops s where s.id = shop_id and s.owner_id = auth.uid())
  );

-- Restrict direct writes; use RPCs
revoke insert, update, delete on public.tickets from authenticated, anon;
revoke insert, update, delete on public.shops from authenticated, anon;
revoke update on public.profiles from anon;

-- ========== RPCs ==========

-- Create shop (promotes user to barber)
create or replace function public.create_my_shop(p_name text, p_city text, p_address text default '')
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  if exists (select 1 from public.shops where owner_id = auth.uid()) then
    raise exception 'You already own a shop';
  end if;
  update public.profiles set role = 'barber' where id = auth.uid();
  insert into public.shops (owner_id, name, city, address)
  values (auth.uid(), trim(p_name), trim(p_city), coalesce(trim(p_address),''))
  returning id into v_id;
  return v_id;
end;
$$;

-- Join queue
create or replace function public.join_queue(p_shop_id uuid, p_service_id uuid)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare
  v_ticket uuid;
  v_name text;
  v_open boolean;
  v_active boolean;
  v_hours jsonb;
  v_dow int;
  v_today jsonb;
  v_now_time time;
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;

  select is_open, is_active, opening_hours into v_open, v_active, v_hours
  from public.shops where id = p_shop_id;
  if not found or not v_active then raise exception 'Shop not found or inactive'; end if;
  if not v_open then raise exception 'Shop is currently closed'; end if;

  -- Check opening hours (server local time approximation; use shop timezone in production cron)
  v_dow := extract(dow from now())::int;
  v_today := v_hours->v_dow::text;
  if v_today is null or v_today = 'null'::jsonb then
    raise exception 'Shop is closed today';
  end if;

  if not exists (
    select 1 from public.services
    where id = p_service_id and shop_id = p_shop_id and is_active = true
  ) then raise exception 'Service not available'; end if;

  if exists (
    select 1 from public.tickets
    where customer_id = auth.uid() and shop_id = p_shop_id and status in ('waiting','serving')
  ) then raise exception 'You already have an active ticket at this shop'; end if;

  select full_name into v_name from public.profiles where id = auth.uid();

  insert into public.tickets (shop_id, service_id, customer_id, customer_name)
  values (p_shop_id, p_service_id, auth.uid(), v_name)
  returning id into v_ticket;
  return v_ticket;
end;
$$;

-- Cancel own ticket
create or replace function public.cancel_my_ticket(p_ticket_id uuid)
returns void
language plpgsql
security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Not authenticated'; end if;
  update public.tickets
  set status = 'cancelled', cancelled_at = now()
  where id = p_ticket_id and customer_id = auth.uid() and status = 'waiting';
  if not found then raise exception 'Ticket not found or cannot be cancelled'; end if;
end;
$$;

-- Start next ticket
create or replace function public.start_next_ticket(p_shop_id uuid)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare v_ticket uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  perform 1 from public.shops where id = p_shop_id for update;

  if exists (select 1 from public.tickets where shop_id = p_shop_id and status = 'serving') then
    raise exception 'A ticket is already being served';
  end if;

  update public.tickets
  set status = 'serving', started_at = now()
  where id = (
    select id from public.tickets
    where shop_id = p_shop_id and status = 'waiting'
    order by created_at asc
    limit 1
    for update skip locked
  )
  returning id into v_ticket;

  if v_ticket is null then raise exception 'Queue is empty'; end if;
  return v_ticket;
end;
$$;

-- Finish current ticket
create or replace function public.finish_current_ticket(p_shop_id uuid)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare v_ticket uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  perform 1 from public.shops where id = p_shop_id for update;

  update public.tickets
  set status = 'done', finished_at = now()
  where shop_id = p_shop_id and status = 'serving'
  returning id into v_ticket;

  if v_ticket is null then raise exception 'No ticket is being served'; end if;
  return v_ticket;
end;
$$;

-- Mark no-show
create or replace function public.mark_no_show(p_shop_id uuid)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare v_ticket uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  perform 1 from public.shops where id = p_shop_id for update;

  update public.tickets
  set status = 'no_show', finished_at = now()
  where shop_id = p_shop_id and status = 'serving'
  returning id into v_ticket;

  if v_ticket is null then raise exception 'No ticket is being served'; end if;
  return v_ticket;
end;
$$;

-- Add walk-in
create or replace function public.add_walkin(p_shop_id uuid, p_service_id uuid, p_customer_name text)
returns uuid
language plpgsql
security definer set search_path = public
as $$
declare v_ticket uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  if not exists (select 1 from public.services where id = p_service_id and shop_id = p_shop_id and is_active = true) then
    raise exception 'Service not available';
  end if;
  if char_length(trim(p_customer_name)) < 1 then raise exception 'Name required'; end if;

  insert into public.tickets (shop_id, service_id, customer_id, customer_name, is_walkin)
  values (p_shop_id, p_service_id, null, trim(p_customer_name), true)
  returning id into v_ticket;
  return v_ticket;
end;
$$;

-- Toggle shop open/closed
create or replace function public.set_shop_open(p_shop_id uuid, p_is_open boolean)
returns void
language plpgsql
security definer set search_path = public
as $$
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  update public.shops set is_open = p_is_open where id = p_shop_id;
end;
$$;

-- Update opening hours
create or replace function public.update_opening_hours(p_shop_id uuid, p_hours jsonb)
returns void
language plpgsql
security definer set search_path = public
as $$
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  update public.shops set opening_hours = p_hours where id = p_shop_id;
end;
$$;

-- Daily reset: cancel leftover waiting tickets (call via cron or manually)
create or replace function public.reset_daily_queue(p_shop_id uuid)
returns integer
language plpgsql
security definer set search_path = public
as $$
declare v_count integer;
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;
  update public.tickets
  set status = 'cancelled', cancelled_at = now()
  where shop_id = p_shop_id and status in ('waiting','serving');
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Barber today stats
create or replace function public.shop_today_stats(p_shop_id uuid)
returns json
language plpgsql
security definer set search_path = public
as $$
declare v_result json;
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()) then
    raise exception 'Not authorized';
  end if;

  select json_build_object(
    'waiting', count(*) filter (where status = 'waiting'),
    'serving', count(*) filter (where status = 'serving'),
    'done_today', count(*) filter (where status = 'done' and finished_at::date = current_date),
    'cancelled_today', count(*) filter (where status = 'cancelled' and cancelled_at::date = current_date),
    'no_show_today', count(*) filter (where status = 'no_show' and finished_at::date = current_date),
    'revenue_today', coalesce(sum(s.price_dzd) filter (where t.status = 'done' and t.finished_at::date = current_date), 0)
  ) into v_result
  from public.tickets t
  left join public.services s on s.id = t.service_id
  where t.shop_id = p_shop_id
    and (t.created_at::date = current_date or t.finished_at::date = current_date or t.cancelled_at::date = current_date);

  return coalesce(v_result, '{"waiting":0,"serving":0,"done_today":0,"cancelled_today":0,"no_show_today":0,"revenue_today":0}'::json);
end;
$$;

-- Estimated wait (minutes) for a shop
create or replace function public.estimate_wait_minutes(p_shop_id uuid)
returns integer
language sql
stable
security definer set search_path = public
as $$
  select coalesce(sum(s.duration_minutes), 0)::integer
  from public.tickets t
  join public.services s on s.id = t.service_id
  where t.shop_id = p_shop_id and t.status in ('waiting','serving');
$$;

-- Grants
revoke all on function public.create_my_shop(text,text,text) from public;
revoke all on function public.join_queue(uuid,uuid) from public;
revoke all on function public.cancel_my_ticket(uuid) from public;
revoke all on function public.start_next_ticket(uuid) from public;
revoke all on function public.finish_current_ticket(uuid) from public;
revoke all on function public.mark_no_show(uuid) from public;
revoke all on function public.add_walkin(uuid,uuid,text) from public;
revoke all on function public.set_shop_open(uuid,boolean) from public;
revoke all on function public.update_opening_hours(uuid,jsonb) from public;
revoke all on function public.reset_daily_queue(uuid) from public;
revoke all on function public.shop_today_stats(uuid) from public;
revoke all on function public.estimate_wait_minutes(uuid) from public;

grant execute on function public.create_my_shop(text,text,text) to authenticated;
grant execute on function public.join_queue(uuid,uuid) to authenticated;
grant execute on function public.cancel_my_ticket(uuid) to authenticated;
grant execute on function public.start_next_ticket(uuid) to authenticated;
grant execute on function public.finish_current_ticket(uuid) to authenticated;
grant execute on function public.mark_no_show(uuid) to authenticated;
grant execute on function public.add_walkin(uuid,uuid,text) to authenticated;
grant execute on function public.set_shop_open(uuid,boolean) to authenticated;
grant execute on function public.update_opening_hours(uuid,jsonb) to authenticated;
grant execute on function public.reset_daily_queue(uuid) to authenticated;
grant execute on function public.shop_today_stats(uuid) to authenticated;
grant execute on function public.estimate_wait_minutes(uuid) to authenticated;

-- Enable Realtime for tickets (run in dashboard if needed):
-- alter publication supabase_realtime add table public.tickets;
