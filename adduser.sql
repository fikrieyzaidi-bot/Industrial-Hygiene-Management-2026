-- =====================================================================
-- ADMIN CREATES A LOGIN WITH PASSWORD  (run ONCE after company.sql; safe to run again)
-- Supabase -> SQL Editor -> New query -> paste this whole file -> Run.
--
-- * "Add user" in the dashboard now creates the login straight away (email or phone + password),
--   already approved, in the admin's own company. No e-mail, no waiting.
-- * Security: a company admin can only add / reset passwords for people in THEIR company.
--   Only the product owner can do this for any company.
-- =====================================================================

-- may the current user manage this login?  (owner: anyone; company admin: own company only)
create or replace function public.ih_can_manage(target_email text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.ih_is_owner()
      or (public.ih_role() = 'admin' and (
            exists (select 1 from public.app_users a where lower(a.email) = lower(target_email) and a.org_id = public.ih_org())
         or exists (select 1 from public.access_requests r where lower(r.email) = lower(target_email) and r.org_id = public.ih_org())))
$$;

-- reset password: now limited to your own company (owner: everyone)
create or replace function public.ih_admin_set_password(target_email text, new_password text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.ih_can_manage(target_email) then raise exception 'You can only reset passwords for people in your own company'; end if;
  if length(coalesce(new_password, '')) < 8 then raise exception 'Password must be at least 8 characters'; end if;
  update auth.users
     set encrypted_password = extensions.crypt(new_password, extensions.gen_salt('bf')),
         email_confirmed_at = coalesce(email_confirmed_at, now()), updated_at = now()
   where lower(email) = lower(target_email);
  if not found then raise exception 'No login found for %', target_email; end if;
end $$;
revoke all on function public.ih_admin_set_password(text, text) from public, anon;
grant execute on function public.ih_admin_set_password(text, text) to authenticated;

-- create (or update) a user with a password, ready to log in
create or replace function public.ih_admin_create_user(p_email text, p_password text, p_name text,
                                                       p_role text default 'editor', p_org uuid default null,
                                                       p_valid date default null, p_phone text default null)
returns text
language plpgsql security definer set search_path = public, extensions as $$
declare e text := lower(trim(p_email)); owner boolean := public.ih_is_owner(); o uuid; uid uuid; other uuid;
begin
  if not (owner or public.ih_role() = 'admin') then raise exception 'Only an admin can add users'; end if;
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email or phone number'; end if;
  if length(coalesce(p_password,'')) < 8 then raise exception 'Password must be at least 8 characters'; end if;
  if coalesce(p_role,'') not in ('viewer','editor','admin') then raise exception 'Plan must be viewer, editor or admin'; end if;
  o := case when owner then coalesce(p_org, public.ih_org()) else public.ih_org() end;
  if o is null then raise exception 'Your account is not linked to a company'; end if;

  -- never take over somebody from another company
  select org_id into other from public.app_users where lower(email) = e;
  if found and other is distinct from o and not owner then
    raise exception 'This email / phone number is already used by another company';
  end if;
  if not found and not owner and exists (select 1 from public.access_requests r where lower(r.email) = e and r.org_id is distinct from o) then
    raise exception 'This email / phone number registered for another company';
  end if;

  -- the person (subscription date is controlled by the guard trigger for company admins)
  insert into public.app_users (email, name, role, org_id, valid_until, approved_at)
  values (e, nullif(trim(p_name),''), p_role, o, p_valid, now())
  on conflict (email) do update set name = coalesce(excluded.name, public.app_users.name), role = excluded.role,
                                    org_id = excluded.org_id, valid_until = excluded.valid_until;

  -- the login
  select id into uid from auth.users where lower(email) = e;
  if uid is null then
    uid := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                            raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                            confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', e,
            extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
            '{"provider":"email","providers":["email"]}'::jsonb,
            jsonb_build_object('name', nullif(trim(p_name),''), 'phone', nullif(trim(coalesce(p_phone,'')),'')),
            now(), now(), '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), uid, uid::text,
            jsonb_build_object('sub', uid::text, 'email', e, 'email_verified', true, 'phone_verified', false),
            'email', now(), now(), now());
  else
    update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
                          email_confirmed_at = coalesce(email_confirmed_at, now()), updated_at = now()
    where id = uid;
  end if;

  delete from public.access_requests where lower(email) = e;
  return 'ok';
end $$;
revoke all on function public.ih_admin_create_user(text, text, text, text, uuid, date, text) from public, anon;
grant execute on function public.ih_admin_create_user(text, text, text, text, uuid, date, text) to authenticated;
