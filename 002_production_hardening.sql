-- QueueCut production hardening migration v2
-- Run ONCE after the already-successful 001_queuecut.sql.
-- This migration does NOT recreate the base schema or delete existing business data.
-- Review the notes at the end before enabling public launch.

begin;

-- -------------------------------------------------------------------
-- 1. Profiles: private to the user; role cannot be changed by clients.
-- -------------------------------------------------------------------
drop policy if exists profiles_select on public.profiles;
drop policy if exists profiles_select_own on public.profiles;
drop policy if exists profiles_update_own on public.profiles;
drop policy if exists profiles_update_basic on public.profiles;

create policy profiles_select_own
on public.profiles for select to authenticated
using (id = auth.uid());

create policy profiles_update_basic
on public.profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

revoke all on public.profiles from anon;
revoke all on public.profiles from authenticated;
grant select on public.profiles to authenticated;
grant update (full_name, phone) on public.profiles to authenticated;

-- -------------------------------------------------------------------
-- 2. Shops: public directory fields only. Private owner data is returned
--    through get_my_shop(), which checks auth.uid() inside the function.
-- -------------------------------------------------------------------
drop policy if exists shops_select_active on public.shops;
drop policy if exists shops_select_public on public.shops;
drop policy if exists shops_select_authenticated on public.shops;
drop policy if exists shops_select_owner on public.shops;

create policy shops_select_public
on public.shops for select to anon
using (is_active = true);

create policy shops_select_authenticated
on public.shops for select to authenticated
using (is_active = true or owner_id = auth.uid());

revoke all on public.shops from anon, authenticated;
grant select (id, name, city, address, is_open, is_active)
on public.shops to anon, authenticated;

create or replace function public.get_my_shop()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare v_shop jsonb;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select to_jsonb(s) into v_shop
  from public.shops s
  where s.owner_id = auth.uid()
  limit 1;

  return v_shop;
end;
$$;

-- Helper used by RLS policies to check shop ownership without granting
-- customers direct SELECT access to private shops.owner_id columns.
create or replace function public.owns_shop(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.shops s
    where s.id = p_shop_id and s.owner_id = auth.uid()
  );
$$;

-- -------------------------------------------------------------------
-- 3. Services: public active services; owner-only writes.
-- -------------------------------------------------------------------
drop policy if exists services_select on public.services;
drop policy if exists services_select_public on public.services;
drop policy if exists services_select_authenticated on public.services;
drop policy if exists services_insert_owner on public.services;
drop policy if exists services_update_owner on public.services;
drop policy if exists services_delete_owner on public.services;

create policy services_select_public
on public.services for select to anon
using (
  is_active = true
  and exists (
    select 1 from public.shops s
    where s.id = shop_id and s.is_active = true
  )
);

create policy services_select_authenticated
on public.services for select to authenticated
using (
  exists (
    select 1 from public.shops s
    where s.id = shop_id and s.is_active = true
  )
  and is_active = true
  or public.owns_shop(shop_id)
);

create policy services_insert_owner
on public.services for insert to authenticated
with check (
  public.owns_shop(shop_id)
);

create policy services_update_owner
on public.services for update to authenticated
using (
  public.owns_shop(shop_id)
)
with check (
  public.owns_shop(shop_id)
);

create policy services_delete_owner
on public.services for delete to authenticated
using (
  public.owns_shop(shop_id)
);

revoke all on public.services from anon, authenticated;
grant select on public.services to anon, authenticated;
grant insert, update, delete on public.services to authenticated;

-- -------------------------------------------------------------------
-- 4. Tickets: customers see their own tickets; owners see their shop queue.
--    All writes must go through validated RPC functions.
-- -------------------------------------------------------------------
drop policy if exists tickets_select on public.tickets;
create policy tickets_select
on public.tickets for select to authenticated
using (
  customer_id = auth.uid()
  or public.owns_shop(shop_id)
);

revoke all on public.tickets from anon, authenticated;
grant select on public.tickets to authenticated;

-- Prevent two active tickets for the same customer in the same shop.
-- If existing data contains duplicates, this migration intentionally stops
-- rather than silently cancelling or deleting customer tickets.
do $$
begin
  if exists (
    select 1
    from public.tickets
    where customer_id is not null
      and status in ('waiting', 'serving')
    group by customer_id, shop_id
    having count(*) > 1
  ) then
    raise exception
      'Cannot add active-ticket safety index: duplicate active tickets already exist. Resolve those records first.';
  end if;
end;
$$;

create unique index if not exists tickets_one_active_per_customer_shop
on public.tickets (customer_id, shop_id)
where customer_id is not null and status in ('waiting', 'serving');

-- -------------------------------------------------------------------
-- 5. Plans and subscription requests.
-- -------------------------------------------------------------------
create table if not exists public.plan_catalog (
  plan public.shop_plan primary key,
  display_name text not null,
  monthly_price_dzd integer not null check (monthly_price_dzd >= 0),
  max_services integer not null check (max_services >= 1),
  monthly_ticket_limit integer,
  enabled boolean not null default true,
  constraint plan_catalog_ticket_limit_check
    check (monthly_ticket_limit is null or monthly_ticket_limit >= 1)
);

insert into public.plan_catalog
  (plan, display_name, monthly_price_dzd, max_services, monthly_ticket_limit)
values
  ('free', 'Free', 0, 3, 100),
  ('starter', 'Starter', 1500, 15, 1000),
  ('pro', 'Pro', 3000, 100, null)
on conflict (plan) do update
set display_name = excluded.display_name,
    monthly_price_dzd = excluded.monthly_price_dzd,
    max_services = excluded.max_services,
    monthly_ticket_limit = excluded.monthly_ticket_limit;

create table if not exists public.subscription_requests (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade,
  requested_plan public.shop_plan not null check (requested_plan <> 'free'),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  note text not null default '',
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists subscription_requests_status_idx
on public.subscription_requests (status, created_at desc);

create unique index if not exists subscription_one_pending_per_shop
on public.subscription_requests (shop_id)
where status = 'pending';

alter table public.plan_catalog enable row level security;
alter table public.subscription_requests enable row level security;

drop policy if exists plan_catalog_read on public.plan_catalog;
drop policy if exists subscription_owner_read on public.subscription_requests;

create policy plan_catalog_read
on public.plan_catalog for select to authenticated
using (enabled = true);

create policy subscription_owner_read
on public.subscription_requests for select to authenticated
using (owner_id = auth.uid());

revoke all on public.plan_catalog from anon, authenticated;
grant select on public.plan_catalog to authenticated;

revoke all on public.subscription_requests from anon, authenticated;
grant select on public.subscription_requests to authenticated;

-- -------------------------------------------------------------------
-- 6. Admin helper. Client users cannot grant themselves the admin role:
--    profiles.role is not included in the client's column-level UPDATE grant.
-- -------------------------------------------------------------------
create or replace function public.is_queuecut_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

-- -------------------------------------------------------------------
-- 7. Customer ticket position and wait estimate.
-- -------------------------------------------------------------------
create or replace function public.my_ticket_position(p_ticket_id uuid)
returns integer
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_shop uuid;
  v_created timestamptz;
  v_status public.ticket_status;
  v_pos integer;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select shop_id, created_at, status
  into v_shop, v_created, v_status
  from public.tickets
  where id = p_ticket_id and customer_id = auth.uid();

  if not found then
    raise exception 'Ticket not found';
  end if;

  if v_status = 'serving' then
    return 0;
  end if;

  if v_status <> 'waiting' then
    return null;
  end if;

  select count(*)::integer + 1
  into v_pos
  from public.tickets
  where shop_id = v_shop
    and status = 'waiting'
    and (
      created_at < v_created
      or (created_at = v_created and id < p_ticket_id)
    );

  return v_pos;
end;
$$;

create or replace function public.ticket_wait_minutes(p_ticket_id uuid)
returns integer
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_shop uuid;
  v_created timestamptz;
  v_status public.ticket_status;
  v_total integer;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select shop_id, created_at, status
  into v_shop, v_created, v_status
  from public.tickets
  where id = p_ticket_id and customer_id = auth.uid();

  if not found then
    raise exception 'Ticket not found';
  end if;

  if v_status = 'serving' then
    return 0;
  end if;

  if v_status <> 'waiting' then
    return null;
  end if;

  select coalesce(sum(s.duration_minutes), 0)::integer
  into v_total
  from public.tickets t
  join public.services s on s.id = t.service_id
  where t.shop_id = v_shop
    and t.status in ('waiting', 'serving')
    and (
      t.status = 'serving'
      or t.created_at < v_created
      or (t.created_at = v_created and t.id < p_ticket_id)
    );

  return v_total;
end;
$$;

-- -------------------------------------------------------------------
-- 8. Shared monthly usage helper: month boundaries follow shop timezone.
-- -------------------------------------------------------------------
create or replace function public.shop_month_start(p_shop_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select (
    date_trunc('month', now() at time zone s.timezone)
    at time zone s.timezone
  )
  from public.shops s
  where s.id = p_shop_id;
$$;

-- -------------------------------------------------------------------
-- 9. Queue admission: serialized per shop, local opening hours, plan cap.
-- -------------------------------------------------------------------
create or replace function public.join_queue(p_shop_id uuid, p_service_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_ticket uuid;
  v_name text;
  v_shop public.shops%rowtype;
  v_now timestamp;
  v_today jsonb;
  v_limit integer;
  v_count integer;
  v_plan public.shop_plan;
  v_month_start timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_shop
  from public.shops
  where id = p_shop_id
  for update;

  if not found or not v_shop.is_active then
    raise exception 'Shop not found or inactive';
  end if;

  if not v_shop.is_open then
    raise exception 'Shop is currently closed';
  end if;

  v_now := now() at time zone v_shop.timezone;
  v_today := v_shop.opening_hours -> extract(dow from v_now)::integer::text;

  if v_today is null or v_today = 'null'::jsonb then
    raise exception 'Shop is closed today';
  end if;

  if jsonb_typeof(v_today) <> 'object'
     or coalesce(v_today ->> 'open', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     or coalesce(v_today ->> 'close', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     or (v_today ->> 'open')::time >= (v_today ->> 'close')::time then
    raise exception 'Shop opening hours are not configured correctly';
  end if;

  if v_now::time < (v_today ->> 'open')::time
     or v_now::time >= (v_today ->> 'close')::time then
    raise exception 'Outside shop opening hours';
  end if;

  if not exists (
    select 1 from public.services
    where id = p_service_id
      and shop_id = p_shop_id
      and is_active = true
  ) then
    raise exception 'Service not available';
  end if;

  if exists (
    select 1 from public.tickets
    where customer_id = auth.uid()
      and shop_id = p_shop_id
      and status in ('waiting', 'serving')
  ) then
    raise exception 'You already have an active ticket at this shop';
  end if;

  v_plan := v_shop.plan;
  if v_shop.plan_expires_at is not null
     and v_shop.plan_expires_at <= now() then
    v_plan := 'free';
  end if;

  select monthly_ticket_limit
  into v_limit
  from public.plan_catalog
  where plan = v_plan and enabled = true;

  if not found then
    raise exception 'Shop plan is unavailable';
  end if;

  v_month_start := public.shop_month_start(p_shop_id);

  if v_limit is not null then
    select count(*) into v_count
    from public.tickets
    where shop_id = p_shop_id
      and created_at >= v_month_start;

    if v_count >= v_limit then
      raise exception 'Monthly plan ticket limit reached';
    end if;
  end if;

  select full_name into v_name
  from public.profiles
  where id = auth.uid();

  insert into public.tickets (shop_id, service_id, customer_id, customer_name)
  values (p_shop_id, p_service_id, auth.uid(), coalesce(v_name, 'Customer'))
  returning id into v_ticket;

  return v_ticket;
end;
$$;

-- -------------------------------------------------------------------
-- 10. Walk-in admission: same plan cap, owner check and serialized shop lock.
-- -------------------------------------------------------------------
create or replace function public.add_walkin(
  p_shop_id uuid,
  p_service_id uuid,
  p_customer_name text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_ticket uuid;
  v_shop public.shops%rowtype;
  v_plan public.shop_plan;
  v_limit integer;
  v_count integer;
  v_month_start timestamptz;
  v_local_now timestamp;
  v_hours jsonb;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select * into v_shop
  from public.shops
  where id = p_shop_id
    and owner_id = auth.uid()
  for update;

  if not found or not v_shop.is_active then
    raise exception 'Not authorized or shop inactive';
  end if;

  if not v_shop.is_open then
    raise exception 'Shop is currently closed';
  end if;

  v_local_now := now() at time zone v_shop.timezone;
  v_hours := v_shop.opening_hours -> extract(dow from v_local_now)::integer::text;

  if v_hours is null or v_hours = 'null'::jsonb
     or jsonb_typeof(v_hours) <> 'object'
     or coalesce(v_hours ->> 'open', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     or coalesce(v_hours ->> 'close', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
     or (v_hours ->> 'open')::time >= (v_hours ->> 'close')::time
     or v_local_now::time < (v_hours ->> 'open')::time
     or v_local_now::time >= (v_hours ->> 'close')::time then
    raise exception 'Outside shop opening hours';
  end if;

  if not exists (
    select 1 from public.services
    where id = p_service_id
      and shop_id = p_shop_id
      and is_active = true
  ) then
    raise exception 'Service not available';
  end if;

  if length(trim(coalesce(p_customer_name, ''))) not between 1 and 80 then
    raise exception 'Invalid customer name';
  end if;

  v_plan := v_shop.plan;
  if v_shop.plan_expires_at is not null
     and v_shop.plan_expires_at <= now() then
    v_plan := 'free';
  end if;

  select monthly_ticket_limit
  into v_limit
  from public.plan_catalog
  where plan = v_plan and enabled = true;

  if not found then
    raise exception 'Shop plan is unavailable';
  end if;

  v_month_start := public.shop_month_start(p_shop_id);

  if v_limit is not null then
    select count(*) into v_count
    from public.tickets
    where shop_id = p_shop_id
      and created_at >= v_month_start;

    if v_count >= v_limit then
      raise exception 'Monthly plan ticket limit reached';
    end if;
  end if;

  insert into public.tickets (
    shop_id, service_id, customer_id, customer_name, is_walkin
  )
  values (
    p_shop_id, p_service_id, null, trim(p_customer_name), true
  )
  returning id into v_ticket;

  return v_ticket;
end;
$$;

-- -------------------------------------------------------------------
-- 11. Enforce active-service count on the database, not the UI.
-- -------------------------------------------------------------------
create or replace function public.enforce_service_plan_limit()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_plan public.shop_plan;
  v_limit integer;
  v_count integer;
  v_expiry timestamptz;
begin
  -- Service-role / trusted backend writes have no end-user auth.uid().
  -- They are trusted server operations; normal client writes are checked below.
  if auth.uid() is null then
    return new;
  end if;

  if tg_op = 'UPDATE' and (old.is_active = true or new.is_active = false) then
    return new;
  end if;

  perform 1
  from public.shops
  where id = new.shop_id and owner_id = auth.uid()
  for update;

  if not found then
    raise exception 'Not authorized';
  end if;

  select plan, plan_expires_at
  into v_plan, v_expiry
  from public.shops
  where id = new.shop_id and owner_id = auth.uid();

  if v_plan is null then
    raise exception 'Not authorized';
  end if;

  if v_expiry is not null and v_expiry <= now() then
    v_plan := 'free';
  end if;

  select max_services into v_limit
  from public.plan_catalog
  where plan = v_plan and enabled = true;

  if v_limit is null then
    raise exception 'Shop plan is unavailable';
  end if;

  select count(*) into v_count
  from public.services
  where shop_id = new.shop_id
    and is_active = true
    and id is distinct from new.id;

  if v_count >= v_limit then
    raise exception 'Your plan service limit has been reached';
  end if;

  return new;
end;
$$;

drop trigger if exists services_plan_limit on public.services;
create trigger services_plan_limit
before insert or update of is_active on public.services
for each row execute function public.enforce_service_plan_limit();

-- -------------------------------------------------------------------
-- 12. Owner settings and subscription workflow.
-- -------------------------------------------------------------------
create or replace function public.update_my_shop(
  p_shop_id uuid,
  p_name text,
  p_city text,
  p_address text,
  p_phone text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  if length(trim(coalesce(p_name, ''))) not between 2 and 100
     or length(trim(coalesce(p_city, ''))) not between 2 and 80
     or length(coalesce(p_address, '')) > 200
     or length(coalesce(p_phone, '')) > 30 then
    raise exception 'Invalid shop details';
  end if;

  update public.shops
  set name = trim(p_name),
      city = trim(p_city),
      address = coalesce(trim(p_address), ''),
      phone = coalesce(trim(p_phone), '')
  where id = p_shop_id and owner_id = auth.uid();

  if not found then
    raise exception 'Shop not found or not authorized';
  end if;
end;
$$;

create or replace function public.request_plan_change(
  p_shop_id uuid,
  p_plan public.shop_plan,
  p_note text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  if p_plan = 'free' then
    raise exception 'Choose a paid plan';
  end if;

  if not exists (
    select 1 from public.shops
    where id = p_shop_id and owner_id = auth.uid() and is_active = true
  ) then
    raise exception 'Not authorized or shop inactive';
  end if;

  insert into public.subscription_requests (
    shop_id, owner_id, requested_plan, note
  )
  values (
    p_shop_id, auth.uid(), p_plan, left(coalesce(p_note, ''), 500)
  )
  returning id into v_id;

  return v_id;
exception
  when unique_violation then
    raise exception 'A request is already pending';
end;
$$;

-- -------------------------------------------------------------------
-- 13. Admin subscription and shop management.
-- -------------------------------------------------------------------
create or replace function public.admin_list_subscription_requests()
returns table (
  id uuid,
  shop_id uuid,
  shop_name text,
  owner_id uuid,
  requested_plan public.shop_plan,
  note text,
  created_at timestamptz,
  status text
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_queuecut_admin() then
    raise exception 'Admin only';
  end if;

  return query
  select r.id, r.shop_id, s.name, r.owner_id, r.requested_plan,
         r.note, r.created_at, r.status
  from public.subscription_requests r
  join public.shops s on s.id = r.shop_id
  order by r.created_at desc;
end;
$$;

create or replace function public.admin_review_subscription(
  p_request_id uuid,
  p_approve boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_req public.subscription_requests%rowtype;
begin
  if not public.is_queuecut_admin() then
    raise exception 'Admin only';
  end if;

  select * into v_req
  from public.subscription_requests
  where id = p_request_id
  for update;

  if not found or v_req.status <> 'pending' then
    raise exception 'Request not found or already reviewed';
  end if;

  update public.subscription_requests
  set status = case when p_approve then 'approved' else 'rejected' end,
      reviewed_by = auth.uid(),
      reviewed_at = now()
  where id = p_request_id;

  if p_approve then
    update public.shops
    set plan = v_req.requested_plan,
        plan_expires_at = now() + interval '1 month'
    where id = v_req.shop_id;
  end if;
end;
$$;

create or replace function public.admin_set_shop_active(
  p_shop_id uuid,
  p_active boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_queuecut_admin() then
    raise exception 'Admin only';
  end if;

  update public.shops
  set is_active = p_active,
      is_open = case when p_active then is_open else false end
  where id = p_shop_id;

  if not found then
    raise exception 'Shop not found';
  end if;
end;
$$;

create or replace function public.admin_list_shops()
returns table (
  id uuid,
  name text,
  city text,
  owner_id uuid,
  is_active boolean,
  is_open boolean,
  plan public.shop_plan,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_queuecut_admin() then
    raise exception 'Admin only';
  end if;

  return query
  select s.id, s.name, s.city, s.owner_id, s.is_active,
         s.is_open, s.plan, s.created_at
  from public.shops s
  order by s.created_at desc;
end;
$$;

create or replace function public.deactivate_my_shop(p_shop_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  update public.shops
  set is_active = false, is_open = false
  where id = p_shop_id and owner_id = auth.uid();

  if not found then
    raise exception 'Shop not found or not authorized';
  end if;
end;
$$;

-- -------------------------------------------------------------------
-- 14. Validate opening-hours JSON.
-- -------------------------------------------------------------------
create or replace function public.update_opening_hours(
  p_shop_id uuid,
  p_hours jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  i integer;
  h jsonb;
begin
  if auth.uid() is null
     or not exists (
       select 1 from public.shops
       where id = p_shop_id and owner_id = auth.uid()
     ) then
    raise exception 'Not authorized';
  end if;

  if p_hours is null or jsonb_typeof(p_hours) is distinct from 'object' then
    raise exception 'Hours must be an object';
  end if;

  for i in 0..6 loop
    h := p_hours -> i::text;

    if h is not null and h <> 'null'::jsonb then
      if jsonb_typeof(h) <> 'object'
         or coalesce(h ->> 'open', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or coalesce(h ->> 'close', '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or (h ->> 'open')::time >= (h ->> 'close')::time then
        raise exception 'Invalid opening hours for day %', i;
      end if;
    end if;
  end loop;

  update public.shops
  set opening_hours = p_hours
  where id = p_shop_id and owner_id = auth.uid();
end;
$$;

-- Daily reset: cancel only leftover waiting tickets; never interrupt a
-- ticket currently being served.
create or replace function public.reset_daily_queue(p_shop_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare v_count integer;
begin
  if auth.uid() is null or not public.owns_shop(p_shop_id) then
    raise exception 'Not authorized';
  end if;

  update public.tickets
  set status = 'cancelled', cancelled_at = now()
  where shop_id = p_shop_id and status = 'waiting';

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- -------------------------------------------------------------------
-- 15. Shop stats use the shop's own timezone.
-- -------------------------------------------------------------------
create or replace function public.shop_today_stats(p_shop_id uuid)
returns json
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_result json;
  v_tz text;
  v_today date;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select timezone into v_tz
  from public.shops
  where id = p_shop_id and owner_id = auth.uid();

  if not found then
    raise exception 'Not authorized';
  end if;

  v_today := (now() at time zone v_tz)::date;

  select json_build_object(
    'waiting', count(*) filter (where t.status = 'waiting'),
    'serving', count(*) filter (where t.status = 'serving'),
    'done_today', count(*) filter (
      where t.status = 'done'
        and (t.finished_at at time zone v_tz)::date = v_today
    ),
    'cancelled_today', count(*) filter (
      where t.status = 'cancelled'
        and (t.cancelled_at at time zone v_tz)::date = v_today
    ),
    'no_show_today', count(*) filter (
      where t.status = 'no_show'
        and (t.finished_at at time zone v_tz)::date = v_today
    ),
    'revenue_today', coalesce(sum(s.price_dzd) filter (
      where t.status = 'done'
        and (t.finished_at at time zone v_tz)::date = v_today
    ), 0)
  )
  into v_result
  from public.tickets t
  left join public.services s on s.id = t.service_id
  where t.shop_id = p_shop_id
    and (
      (t.created_at at time zone v_tz)::date = v_today
      or (t.finished_at at time zone v_tz)::date = v_today
      or (t.cancelled_at at time zone v_tz)::date = v_today
    );

  return coalesce(
    v_result,
    '{"waiting":0,"serving":0,"done_today":0,"cancelled_today":0,"no_show_today":0,"revenue_today":0}'::json
  );
end;
$$;

-- -------------------------------------------------------------------
-- 16. Secure execution: only authenticated users can call user RPCs.
--     Trigger helper is not callable directly by clients.
-- -------------------------------------------------------------------
revoke all on function public.get_my_shop() from public, anon;
revoke all on function public.owns_shop(uuid) from public, anon;
revoke all on function public.is_queuecut_admin() from public, anon;
revoke all on function public.my_ticket_position(uuid) from public, anon;
revoke all on function public.ticket_wait_minutes(uuid) from public, anon;
revoke all on function public.shop_month_start(uuid) from public, anon, authenticated;
revoke all on function public.enforce_service_plan_limit() from public, anon, authenticated;

revoke all on function public.join_queue(uuid, uuid) from public, anon;
revoke all on function public.add_walkin(uuid, uuid, text) from public, anon;
revoke all on function public.create_my_shop(text, text, text) from public, anon;
revoke all on function public.cancel_my_ticket(uuid) from public, anon;
revoke all on function public.start_next_ticket(uuid) from public, anon;
revoke all on function public.finish_current_ticket(uuid) from public, anon;
revoke all on function public.mark_no_show(uuid) from public, anon;
revoke all on function public.set_shop_open(uuid, boolean) from public, anon;
revoke all on function public.update_opening_hours(uuid, jsonb) from public, anon;
revoke all on function public.reset_daily_queue(uuid) from public, anon;
revoke all on function public.shop_today_stats(uuid) from public, anon;
revoke all on function public.estimate_wait_minutes(uuid) from public, anon;

revoke all on function public.update_my_shop(uuid, text, text, text, text) from public, anon;
revoke all on function public.request_plan_change(uuid, public.shop_plan, text) from public, anon;
revoke all on function public.admin_list_subscription_requests() from public, anon;
revoke all on function public.admin_list_shops() from public, anon;
revoke all on function public.admin_set_shop_active(uuid, boolean) from public, anon;
revoke all on function public.admin_review_subscription(uuid, boolean) from public, anon;
revoke all on function public.deactivate_my_shop(uuid) from public, anon;

grant execute on function public.get_my_shop() to authenticated;
grant execute on function public.owns_shop(uuid) to authenticated;
grant execute on function public.my_ticket_position(uuid) to authenticated;
grant execute on function public.ticket_wait_minutes(uuid) to authenticated;
grant execute on function public.join_queue(uuid, uuid) to authenticated;
grant execute on function public.add_walkin(uuid, uuid, text) to authenticated;
grant execute on function public.create_my_shop(text, text, text) to authenticated;
grant execute on function public.cancel_my_ticket(uuid) to authenticated;
grant execute on function public.start_next_ticket(uuid) to authenticated;
grant execute on function public.finish_current_ticket(uuid) to authenticated;
grant execute on function public.mark_no_show(uuid) to authenticated;
grant execute on function public.set_shop_open(uuid, boolean) to authenticated;
grant execute on function public.update_opening_hours(uuid, jsonb) to authenticated;
grant execute on function public.reset_daily_queue(uuid) to authenticated;
grant execute on function public.shop_today_stats(uuid) to authenticated;
grant execute on function public.estimate_wait_minutes(uuid) to authenticated;

grant execute on function public.update_my_shop(uuid, text, text, text, text) to authenticated;
grant execute on function public.request_plan_change(uuid, public.shop_plan, text) to authenticated;
grant execute on function public.admin_list_subscription_requests() to authenticated;
grant execute on function public.admin_list_shops() to authenticated;
grant execute on function public.admin_set_shop_active(uuid, boolean) to authenticated;
grant execute on function public.admin_review_subscription(uuid, boolean) to authenticated;
grant execute on function public.deactivate_my_shop(uuid) to authenticated;

-- -------------------------------------------------------------------
-- 17. Enable Realtime for tickets (safe to run more than once).
-- -------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table public.tickets;
exception
  when duplicate_object then null;
  when undefined_object then
    raise notice 'supabase_realtime publication is unavailable; enable it in Supabase Dashboard if needed';
end;
$$;

commit;

-- -------------------------------------------------------------------
-- AFTER MIGRATION
-- -------------------------------------------------------------------
-- 1) The frontend must load the owner's private shop record using:
--      supabase.rpc('get_my_shop')
--    instead of:
--      supabase.from('shops').select('*').eq('owner_id', user.id).maybeSingle()
--    Public directory queries can continue selecting only:
--      id,name,city,address,is_open,is_active
--
-- 2) Promote the trusted platform operator manually, replacing the UUID:
--      update public.profiles set role = 'admin'
--      where id = '<AUTH USER UUID>';
--
-- 3) Do not expose the Supabase service_role key in frontend code.
-- 4) Subscription requests are manually reviewed; this migration does not
--    integrate a payment gateway.
-- 5) Test signup, shop creation, public directory, customer ticket, barber
--    queue actions, plan limits and admin actions before any public launch.
