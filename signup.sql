-- =====================================================================
-- Registration with admin approval: email OR phone (run ONCE; safe to run again)
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.
-- ORDER: setup.sql -> signup.sql -> company.sql.  If you ever run this file again, run company.sql again afterwards.
-- =====================================================================

-- 1) People who registered and are waiting for approval
create table if not exists public.access_requests (
  email      text primary key,          -- login ID (real email, or phone as 60123456789@ihcc.app)
  name       text,
  company    text,
  phone      text,
  created_at timestamptz not null default now()
);
alter table public.access_requests add column if not exists phone text;
alter table public.app_users       add column if not exists phone text;

alter table public.access_requests enable row level security;

drop policy if exists "request own access" on public.access_requests;
create policy "request own access" on public.access_requests for insert to authenticated
  with check (lower(email) = lower(auth.jwt() ->> 'email'));
drop policy if exists "see own request or admin sees all" on public.access_requests;
create policy "see own request or admin sees all" on public.access_requests for select to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email') or public.ih_role() = 'admin');
drop policy if exists "admin manages requests" on public.access_requests;
create policy "admin manages requests" on public.access_requests for delete to authenticated
  using (public.ih_role() = 'admin');

-- 2) Every new registration automatically lands in "Pending sign-ups"
--    (works even if the person never logs in afterwards)
create or replace function public.ih_new_signup() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.app_users where lower(email) = lower(new.email)) then
    insert into public.access_requests (email, name, company, phone)
    values (lower(new.email),
            new.raw_user_meta_data ->> 'name',
            new.raw_user_meta_data ->> 'company',
            new.raw_user_meta_data ->> 'phone')
    on conflict (email) do nothing;
  end if;
  return new;
end $$;

drop trigger if exists ih_on_signup on auth.users;
create trigger ih_on_signup after insert on auth.users
  for each row execute function public.ih_new_signup();

-- 3) Admin tools used by the dashboard (only admins can run them)
--    Reset a user's password (also marks the account as confirmed)
create extension if not exists pgcrypto with schema extensions;
create or replace function public.ih_admin_set_password(target_email text, new_password text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if public.ih_role() is distinct from 'admin' then raise exception 'Only an admin can reset passwords'; end if;
  if length(coalesce(new_password, '')) < 8 then raise exception 'Password must be at least 8 characters'; end if;
  update auth.users
     set encrypted_password = extensions.crypt(new_password, extensions.gen_salt('bf')),
         email_confirmed_at = coalesce(email_confirmed_at, now()),
         updated_at = now()
   where lower(email) = lower(target_email);
  if not found then raise exception 'No login found for %', target_email; end if;
end $$;
revoke all on function public.ih_admin_set_password(text, text) from public, anon;
grant execute on function public.ih_admin_set_password(text, text) to authenticated;

--    Confirm an account stuck at "Waiting for verification"
create or replace function public.ih_admin_confirm(target_email text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.ih_role() is distinct from 'admin' then raise exception 'Only an admin can confirm accounts'; end if;
  update auth.users set email_confirmed_at = coalesce(email_confirmed_at, now()) where lower(email) = lower(target_email);
end $$;
revoke all on function public.ih_admin_confirm(text) from public, anon;
grant execute on function public.ih_admin_confirm(text) to authenticated;

-- 4) Anyone who registered earlier but isn't approved yet -> add to Pending sign-ups
insert into public.access_requests (email, name, company, phone)
select lower(u.email), u.raw_user_meta_data ->> 'name', u.raw_user_meta_data ->> 'company', u.raw_user_meta_data ->> 'phone'
from auth.users u
where u.email is not null
  and not exists (select 1 from public.app_users a where lower(a.email) = lower(u.email))
on conflict (email) do nothing;

-- =====================================================================
-- 5) SUBSCRIPTIONS: each user has a plan (Viewer / Editor / Admin) and a "valid until" date.
--    When the date has passed, the database itself stops giving that person access.
--    Leave valid_until empty for no expiry (e.g. yourself, the owner).
-- =====================================================================
alter table public.app_users add column if not exists company     text;
alter table public.app_users add column if not exists valid_until date;
alter table public.app_users add column if not exists approved_at timestamptz;

create or replace function public.ih_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.app_users
  where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
    and (valid_until is null or valid_until >= (now() at time zone 'Asia/Kuala_Lumpur')::date)
$$;

-- =====================================================================
-- 6) REGISTRATION WITHOUT EMAILS / WITHOUT LIMITS
--    The app registers people through this function instead of Supabase's e-mail sign-up,
--    so no confirmation e-mail is sent and the free-plan e-mail limit never applies.
--    The account is created already activated; it still needs the admin's approval
--    (it lands in Pending sign-ups through the trigger above).
-- =====================================================================
create or replace function public.ih_register(p_email text, p_password text, p_name text,
                                              p_company text default null, p_phone text default null)
returns text
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid := gen_random_uuid(); e text := lower(trim(p_email));
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Invalid email or phone number'; end if;
  if length(coalesce(p_password,'')) < 8 then raise exception 'Password must be at least 8 characters'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'Please enter your full name'; end if;
  if exists (select 1 from auth.users where lower(email) = e) then raise exception 'already registered'; end if;
  -- basic flood protection: at most 30 new registrations per hour in total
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
                             'phone', nullif(trim(coalesce(p_phone,'')),'')),
          now(), now(), '', '', '', '');

  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid, uid::text,
          jsonb_build_object('sub', uid::text, 'email', e, 'email_verified', true, 'phone_verified', false),
          'email', now(), now(), now());
  return 'ok';
end $$;
revoke all on function public.ih_register(text, text, text, text, text) from public;
grant execute on function public.ih_register(text, text, text, text, text) to anon, authenticated;

-- Activate anyone who is still "Waiting for verification"
update auth.users set email_confirmed_at = now() where email_confirmed_at is null;
