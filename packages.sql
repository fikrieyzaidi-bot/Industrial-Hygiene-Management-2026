-- =====================================================================
-- COMPANY PACKAGES & USER LIMITS  (run ONCE after company.sql and adduser.sql; safe to run again)
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.
--
--   Package        Users       What's included
--   trial          2           everything (to try)
--   basic          2           dashboard + CEM, Noise (NRA), CHRA reports - download as PDF only
--   professional   5           everything: + Word (editable), Excel and PowerPoint presentations
--   enterprise     unlimited   everything
--
-- The owner chooses each company's package (and can give extra seats with max_users).
-- The database refuses to add / approve / move / renew a user when the company is full.
-- Only users with an active subscription count. Your own company is Enterprise.
-- =====================================================================
alter table public.organizations add column if not exists plan      text not null default 'trial';
alter table public.organizations add column if not exists max_users int;   -- empty = package default
do $$ begin
  alter table public.organizations add constraint organizations_plan_chk
    check (plan in ('trial','basic','professional','enterprise'));
exception when duplicate_object then null; end $$;

update public.organizations set plan = 'enterprise' where is_main and plan = 'trial';

-- seats allowed for a company (null = unlimited)
create or replace function public.ih_seats(o uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(max_users, case plan when 'trial' then 2 when 'basic' then 2 when 'professional' then 5 else null end)
  from public.organizations where id = o
$$;

-- active users of a company (subscription not ended)
create or replace function public.ih_seats_used(o uuid, except_email text default null) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.app_users
  where org_id = o and lower(email) is distinct from lower(except_email)
    and (valid_until is null or valid_until >= (now() at time zone 'Asia/Kuala_Lumpur')::date)
$$;

-- the limit itself
create or replace function public.ih_check_seats() returns trigger
language plpgsql security definer set search_path = public as $$
declare lim int; used int; today date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
        becomes_active boolean; p text;
begin
  if new.org_id is null then return new; end if;
  if coalesce(auth.jwt() ->> 'email', '') = '' then return new; end if;   -- SQL Editor: no limit
  becomes_active := (new.valid_until is null or new.valid_until >= today) and (
        tg_op = 'INSERT'
     or new.org_id is distinct from old.org_id
     or not (old.valid_until is null or old.valid_until >= today));
  if not becomes_active then return new; end if;
  lim := public.ih_seats(new.org_id);
  if lim is null then return new; end if;
  used := public.ih_seats_used(new.org_id, new.email);
  if used >= lim then
    select plan into p from public.organizations where id = new.org_id;
    raise exception 'User limit reached: the % package allows % users and % are already active. Upgrade the package to add more users.',
      initcap(p), lim, used;
  end if;
  return new;
end $$;
drop trigger if exists ih_app_users_seats on public.app_users;
create trigger ih_app_users_seats before insert or update on public.app_users
  for each row execute function public.ih_check_seats();

-- company admins may NOT change their own package / seats (only the owner can)
drop policy if exists "company admin renames own company" on public.organizations;
create or replace function public.ih_guard_org() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(auth.jwt() ->> 'email', '') <> '' and not public.ih_is_owner() then
    new.plan := old.plan; new.max_users := old.max_users; new.is_main := old.is_main; new.code := old.code;
  end if;
  return new;
end $$;
drop trigger if exists ih_org_guard on public.organizations;
create trigger ih_org_guard before update on public.organizations
  for each row execute function public.ih_guard_org();
create policy "company admin renames own company" on public.organizations for update to authenticated
  using (public.ih_role() = 'admin' and id = public.ih_org()) with check (public.ih_role() = 'admin' and id = public.ih_org());

select name, plan, public.ih_seats(id) as user_limit, public.ih_seats_used(id) as users_now from public.organizations order by created_at;
