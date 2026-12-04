-- Run in Supabase SQL Editor as a project owner after both migrations.
-- Schema/policy smoke assertions; not a substitute for authenticated end-to-end tests.
do $$
begin
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='profiles' and policyname='profiles_select_own') then
    raise exception 'Missing private profile read policy';
  end if;
  if exists(select 1 from pg_policies where schemaname='public' and tablename='profiles' and policyname='profiles_select') then
    raise exception 'Unsafe legacy profiles_select policy still exists';
  end if;
  if has_table_privilege('anon','public.profiles','SELECT') then
    raise exception 'Anonymous role must not read profiles';
  end if;
  if has_table_privilege('anon','public.tickets','SELECT') then
    raise exception 'Anonymous role must not read tickets';
  end if;
  if not exists(select 1 from information_schema.tables where table_schema='public' and table_name='subscription_requests') then
    raise exception 'Missing subscription_requests table';
  end if;
  if not exists(select 1 from pg_proc where proname='my_ticket_position') then
    raise exception 'Missing my_ticket_position RPC';
  end if;
  if not exists(select 1 from pg_proc where proname='admin_review_subscription') then
    raise exception 'Missing admin subscription review RPC';
  end if;
  if not exists(select 1 from pg_proc where proname='admin_list_shops') then
    raise exception 'Missing admin shop management RPC';
  end if;
  raise notice 'QueueCut schema smoke tests passed';
end $$;
