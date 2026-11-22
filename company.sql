-- =====================================================================
-- COMPANY SEPARATION (multi-company / multi-tenant)  -- run ONCE after setup.sql and signup.sql
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.  Safe to run again.
--
-- * Every user belongs to one company (organisation).
-- * Jobs, CEM reports, settings (company details, site map) and files are only visible
--   to users of the SAME company. This is enforced by the database itself.
-- * The product OWNER (you) manages all companies, users and approvals, but does NOT see
--   other companies' jobs or reports.
-- * People are grouped by the COMPANY NAME they type at registration (capitals, spaces,
--   punctuation and "Sdn Bhd / Bhd / PLT" are ignored). A matching name puts them in that
--   company's Pending sign-ups; they only get access after approval. A new name = new company.
-- =====================================================================

-- ---------- 1) companies ----------
create table if not exists public.organizations (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  code       text unique,
  is_main    boolean not null default false,
  created_at timestamptz not null default now()
);
create or replace function public.ih_new_code() returns text language sql volatile as $$
  select upper(substr(translate(encode(extensions.gen_random_bytes(6),'base64'),'+/=0O1Il','XYZ23456'),1,6))
$$;
alter table public.organizations alter column code set default public.ih_new_code();

-- the first company = yours; all existing data goes there
insert into public.organizations (name, is_main)
select 'ES Techventure', true
where not exists (select 1 from public.organizations where is_main);
update public.organizations set code = public.ih_new_code() where code is null;

alter table public.app_users       add column if not exists org_id   uuid references public.organizations(id) on delete set null;
alter table public.app_users       add column if not exists is_owner boolean not null default false;
alter table public.access_requests add column if not exists org_id   uuid references public.organizations(id) on delete cascade;
alter table public.access_requests add column if not exists org_code text;

update public.app_users set org_id = (select id from public.organizations where is_main) where org_id is null;

-- YOU are the product owner (change / add your login e-mails here if needed)
update public.app_users set is_owner = true, role = 'admin', valid_until = null
where lower(email) in ('fikrieyzaidi@gmail.com', 'fikri01@ihcc.app');

-- company-name matching key: "ES Techventure Sdn. Bhd." = "es techventure"
create or replace function public.ih_norm(t text) returns text language sql immutable as $$
  select trim(regexp_replace(
           regexp_replace(regexp_replace(lower(coalesce(t,'')), '[^a-z0-9]+', ' ', 'g'),
                          '\m(sdn|bhd|berhad|plt|ltd|limited|inc)\M', ' ', 'g'),
           '\s+', ' ', 'g'))
$$;
create index if not exists organizations_name_key on public.organizations (public.ih_norm(name));

-- ---------- 2) who am I ----------
create or replace function public.ih_org() returns uuid
language sql stable security definer set search_path = public as $$
  select org_id from public.app_users
  where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    and (valid_until is null or valid_until >= (now() at time zone 'Asia/Kuala_Lumpur')::date)
$$;
create or replace function public.ih_is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_owner from public.app_users
                   where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))), false)
$$;

-- ---------- 3) tag every row with its company ----------
alter table public.ih_jobs     add column if not exists org_id uuid references public.organizations(id) on delete cascade;
alter table public.ih_settings add column if not exists org_id uuid references public.organizations(id) on delete cascade;
alter table public.cem_reports add column if not exists org_id uuid references public.organizations(id) on delete cascade;
update public.ih_jobs     set org_id = (select id from public.organizations where is_main) where org_id is null;
update public.ih_settings set org_id = (select id from public.organizations where is_main) where org_id is null;
update public.cem_reports set org_id = (select id from public.organizations where is_main) where org_id is null;
alter table public.ih_jobs     alter column org_id set not null;
alter table public.ih_settings alter column org_id set not null;
alter table public.cem_reports alter column org_id set not null;

-- the same job / setting / report id may exist in different companies
do $$ begin
  if (select count(*) from information_schema.key_column_usage k join information_schema.table_constraints t
        on t.constraint_name = k.constraint_name and t.table_name = k.table_name
      where t.table_schema='public' and t.table_name='ih_jobs' and t.constraint_type='PRIMARY KEY') = 1 then
    alter table public.ih_jobs drop constraint ih_jobs_pkey;  alter table public.ih_jobs add primary key (org_id, id);
  end if;
  if (select count(*) from information_schema.key_column_usage k join information_schema.table_constraints t
        on t.constraint_name = k.constraint_name and t.table_name = k.table_name
      where t.table_schema='public' and t.table_name='ih_settings' and t.constraint_type='PRIMARY KEY') = 1 then
    alter table public.ih_settings drop constraint ih_settings_pkey;  alter table public.ih_settings add primary key (org_id, key);
  end if;
  if (select count(*) from information_schema.key_column_usage k join information_schema.table_constraints t
        on t.constraint_name = k.constraint_name and t.table_name = k.table_name
      where t.table_schema='public' and t.table_name='cem_reports' and t.constraint_type='PRIMARY KEY') = 1 then
    alter table public.cem_reports drop constraint cem_reports_pkey;  alter table public.cem_reports add primary key (org_id, id);
  end if;
end $$;

-- the database fills in the company automatically; nobody can write into another company
create or replace function public.ih_set_org() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then new.org_id := public.ih_org();
  else new.org_id := old.org_id; end if;
  if new.org_id is null then raise exception 'Your account is not linked to a company'; end if;
  return new;
end $$;
drop trigger if exists ih_jobs_org on public.ih_jobs;
create trigger ih_jobs_org before insert or update on public.ih_jobs for each row execute function public.ih_set_org();
drop trigger if exists ih_settings_org on public.ih_settings;
create trigger ih_settings_org before insert or update on public.ih_settings for each row execute function public.ih_set_org();
drop trigger if exists cem_reports_org on public.cem_reports;
create trigger cem_reports_org before insert or update on public.cem_reports for each row execute function public.ih_set_org();

-- ---------- 4) data rules: only your own company ----------
drop policy if exists "approved users read jobs" on public.ih_jobs;
create policy "approved users read jobs" on public.ih_jobs for select to authenticated
  using (public.ih_role() is not null and org_id = public.ih_org());
drop policy if exists "editors write jobs" on public.ih_jobs;
create policy "editors write jobs" on public.ih_jobs for all to authenticated
  using (public.ih_role() in ('admin','editor') and org_id = public.ih_org())
  with check (public.ih_role() in ('admin','editor') and org_id = public.ih_org());

drop policy if exists "approved users read settings" on public.ih_settings;
create policy "approved users read settings" on public.ih_settings for select to authenticated
  using (public.ih_role() is not null and org_id = public.ih_org());
drop policy if exists "editors write settings" on public.ih_settings;
create policy "editors write settings" on public.ih_settings for all to authenticated
  using (public.ih_role() in ('admin','editor') and org_id = public.ih_org())
  with check (public.ih_role() in ('admin','editor') and org_id = public.ih_org());

drop policy if exists "approved users read reports" on public.cem_reports;
create policy "approved users read reports" on public.cem_reports for select to authenticated
  using (public.ih_role() is not null and org_id = public.ih_org());
drop policy if exists "editors write reports" on public.cem_reports;
create policy "editors write reports" on public.cem_reports for insert to authenticated
  with check (public.ih_role() in ('admin','editor') and org_id = public.ih_org());
drop policy if exists "editors update reports" on public.cem_reports;
create policy "editors update reports" on public.cem_reports for update to authenticated
  using (public.ih_role() in ('admin','editor') and org_id = public.ih_org())
  with check (public.ih_role() in ('admin','editor') and org_id = public.ih_org());
drop policy if exists "admins delete reports" on public.cem_reports;
create policy "admins delete reports" on public.cem_reports for delete to authenticated
  using (public.ih_role() = 'admin' and org_id = public.ih_org());

-- ---------- 5) files: report folders and the company logo belong to one company ----------
create or replace function public.ih_path_ok(p text) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when p is null then false
    when p = 'company-' || public.ih_org()::text then true
    when p = 'company' then exists (select 1 from public.organizations where id = public.ih_org() and is_main)
    when p like 'company-%' then false
    else not exists (select 1 from public.cem_reports where id = p and org_id is distinct from public.ih_org())
  end
$$;
drop policy if exists "approved read cem files" on storage.objects;
create policy "approved read cem files" on storage.objects for select to authenticated
  using (bucket_id = 'cem-files' and public.ih_role() is not null and public.ih_path_ok((storage.foldername(name))[1]));
drop policy if exists "editors add cem files" on storage.objects;
create policy "editors add cem files" on storage.objects for insert to authenticated
  with check (bucket_id = 'cem-files' and public.ih_role() in ('admin','editor') and public.ih_path_ok((storage.foldername(name))[1]));
drop policy if exists "editors change cem files" on storage.objects;
create policy "editors change cem files" on storage.objects for update to authenticated
  using (bucket_id = 'cem-files' and public.ih_role() in ('admin','editor') and public.ih_path_ok((storage.foldername(name))[1]));
drop policy if exists "editors remove cem files" on storage.objects;
create policy "editors remove cem files" on storage.objects for delete to authenticated
  using (bucket_id = 'cem-files' and public.ih_role() in ('admin','editor') and public.ih_path_ok((storage.foldername(name))[1]));

-- ---------- 6) users & approvals: company admins see their own company; the owner sees all ----------
alter table public.organizations enable row level security;
drop policy if exists "see own company or owner sees all" on public.organizations;
create policy "see own company or owner sees all" on public.organizations for select to authenticated
  using (public.ih_is_owner() or id = public.ih_org());
drop policy if exists "owner manages companies" on public.organizations;
create policy "owner manages companies" on public.organizations for all to authenticated
  using (public.ih_is_owner()) with check (public.ih_is_owner());
drop policy if exists "company admin renames own company" on public.organizations;
create policy "company admin renames own company" on public.organizations for update to authenticated
  using (public.ih_role() = 'admin' and id = public.ih_org()) with check (public.ih_role() = 'admin' and id = public.ih_org());

drop policy if exists "see own row or admin sees all" on public.app_users;
create policy "see own row or admin sees all" on public.app_users for select to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email') or public.ih_is_owner()
         or (public.ih_role() = 'admin' and org_id = public.ih_org()));
drop policy if exists "admin manages users" on public.app_users;
create policy "admin manages users" on public.app_users for all to authenticated
  using (public.ih_is_owner() or (public.ih_role() = 'admin' and org_id = public.ih_org()))
  with check (public.ih_is_owner() or (public.ih_role() = 'admin' and org_id = public.ih_org()));

-- only the owner can create another owner, and only the owner sets subscription dates.
-- Staff approved by a company admin get the same end date as that admin's own subscription.
create or replace function public.ih_guard_owner() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- applies to people using the app; direct changes in the Supabase SQL Editor are not limited
  if coalesce(auth.jwt() ->> 'email', '') <> '' and not public.ih_is_owner() then
    if tg_op = 'UPDATE' then
      new.is_owner := old.is_owner;  new.valid_until := old.valid_until;
    else
      new.is_owner := false;
      new.valid_until := (select valid_until from public.app_users
                          where lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));
    end if;
  end if;
  return new;
end $$;
drop trigger if exists ih_app_users_guard on public.app_users;
create trigger ih_app_users_guard before insert or update on public.app_users
  for each row execute function public.ih_guard_owner();

drop policy if exists "see own request or admin sees all" on public.access_requests;
create policy "see own request or admin sees all" on public.access_requests for select to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email') or public.ih_is_owner()
         or (public.ih_role() = 'admin' and org_id = public.ih_org()));
drop policy if exists "admin manages requests" on public.access_requests;
create policy "admin manages requests" on public.access_requests for delete to authenticated
  using (public.ih_is_owner() or (public.ih_role() = 'admin' and org_id = public.ih_org()));
drop policy if exists "owner assigns requests" on public.access_requests;
create policy "owner assigns requests" on public.access_requests for update to authenticated
  using (public.ih_is_owner()) with check (public.ih_is_owner());

-- ---------- 7) registration with a company code ----------
create or replace function public.ih_new_signup() returns trigger
language plpgsql security definer set search_path = public as $$
declare c text := upper(trim(coalesce(new.raw_user_meta_data ->> 'org_code', ''))); o uuid;
        k text := public.ih_norm(new.raw_user_meta_data ->> 'company');
begin
  if c <> '' then select id into o from public.organizations where code = c; end if;
  if o is null and k <> '' then
    select id into o from public.organizations where public.ih_norm(name) = k order by created_at limit 1;
  end if;
  if not exists (select 1 from public.app_users where lower(email) = lower(new.email)) then
    insert into public.access_requests (email, name, company, phone, org_id, org_code)
    values (lower(new.email), new.raw_user_meta_data ->> 'name', new.raw_user_meta_data ->> 'company',
            new.raw_user_meta_data ->> 'phone', o, nullif(c, ''))
    on conflict (email) do nothing;
  end if;
  return new;
end $$;

drop function if exists public.ih_register(text, text, text, text, text);
create or replace function public.ih_register(p_email text, p_password text, p_name text,
                                              p_company text default null, p_phone text default null,
                                              p_code text default null)
returns text
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := gen_random_uuid(); e text := lower(trim(p_email)); c text := upper(trim(coalesce(p_code,'')));
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Invalid email or phone number'; end if;
  if length(coalesce(p_password,'')) < 8 then raise exception 'Password must be at least 8 characters'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'Please enter your full name'; end if;
  if length(trim(coalesce(p_company,''))) < 2 then raise exception 'Please enter your company name'; end if;
  if c <> '' and not exists (select 1 from public.organizations where code = c) then
    raise exception 'Company code not found. Check the code with your company administrator, or leave it empty to register a new company.';
  end if;
  if exists (select 1 from auth.users where lower(email) = e) then raise exception 'already registered'; end if;
  if (select count(*) from auth.users where created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Too many registrations right now, please try again later';
  end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', e,
          extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb,
          jsonb_build_object('name', trim(p_name), 'company', nullif(trim(coalesce(p_company,'')),''),
                             'phone', nullif(trim(coalesce(p_phone,'')),''), 'org_code', nullif(c,'')),
          now(), now(), '', '', '', '');
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid, uid::text,
          jsonb_build_object('sub', uid::text, 'email', e, 'email_verified', true, 'phone_verified', false),
          'email', now(), now(), now());
  return 'ok';
end $$;
revoke all on function public.ih_register(text, text, text, text, text, text) from public;
grant execute on function public.ih_register(text, text, text, text, text, text) to anon, authenticated;

-- ---------- 8) live updates keep working (they follow the rules above) ----------
do $$ begin
  alter publication supabase_realtime add table public.ih_jobs, public.ih_settings;
exception when others then null; end $$;

-- Check: your company and its code
select name as company, code as company_code, is_main from public.organizations order by created_at;
