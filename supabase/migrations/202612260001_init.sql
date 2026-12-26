-- TrackLab: Supabase schema migration
-- Derived from the current Base44 Category, Post and User models.
-- Apply in a fresh Supabase project's SQL Editor.
--
-- IMPORTANT: The first registered account becomes admin. Keep public sign-up
-- disabled / invite-only until the owner's account has been created.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  full_name text,
  role text not null default 'user' check (role in ('admin', 'user')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  slug text not null unique,
  description text not null default '',
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.mods (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 3 and 80),
  category_id uuid not null references public.categories(id) on delete restrict,
  category_name text not null,
  version text not null default '',
  status text not null default 'approved' check (status in ('approved', 'not_installable')),
  description text not null check (char_length(description) between 20 and 1000),
  requirements text not null default '',
  install_steps text not null default '',
  main_image text,
  main_image_alt text not null default '',
  gallery text[] not null default '{}',
  gallery_alts text[] not null default '{}',
  author_name text not null default 'TrackLab',
  archive_path text,
  file_name text,
  file_size bigint not null default 0 check (file_size >= 0),
  downloads bigint not null default 0 check (downloads >= 0),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint mods_gallery_limit check (cardinality(gallery) <= 6),
  constraint mods_gallery_alt_count check (cardinality(gallery) = cardinality(gallery_alts))
);

create index if not exists mods_category_created_idx
  on public.mods (category_id, created_at desc);
create index if not exists mods_status_created_idx
  on public.mods (status, created_at desc);
create index if not exists mods_title_search_idx
  on public.mods using gin (to_tsvector('simple', coalesce(title, '') || ' ' || coalesce(author_name, '')));

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at before update on public.profiles
for each row execute function public.set_updated_at();

drop trigger if exists categories_set_updated_at on public.categories;
create trigger categories_set_updated_at before update on public.categories
for each row execute function public.set_updated_at();

drop trigger if exists mods_set_updated_at on public.mods;
create trigger mods_set_updated_at before update on public.mods
for each row execute function public.set_updated_at();

-- A SECURITY DEFINER helper avoids recursive profile RLS checks.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  );
$$;

revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- First registered account becomes admin, subsequent accounts are ordinary users.
-- The advisory lock makes the decision safe if two registrations arrive together.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  assigned_role text;
begin
  perform pg_advisory_xact_lock(714202612);
  if exists (select 1 from public.profiles where role = 'admin') then
    assigned_role := 'user';
  else
    assigned_role := 'admin';
  end if;

  insert into public.profiles (id, email, full_name, role)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', ''),
    assigned_role
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_tracklab on auth.users;
create trigger on_auth_user_created_tracklab
after insert on auth.users
for each row execute function public.handle_new_auth_user();

-- Backfill accounts that already existed before this trigger was installed.
-- The oldest account becomes the initial admin if no profile has been created yet.
with ranked_auth_users as (
  select
    u.id,
    u.email,
    coalesce(u.raw_user_meta_data ->> 'full_name', u.raw_user_meta_data ->> 'name', '') as full_name,
    row_number() over (order by u.created_at, u.id) as account_rank
  from auth.users u
)
insert into public.profiles (id, email, full_name, role)
select id, email, full_name, case when account_rank = 1 then 'admin' else 'user' end
from ranked_auth_users
on conflict (id) do nothing;

-- Admin role changes are atomic and cannot demote the last administrator.
create or replace function public.set_profile_role(target_user_id uuid, new_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  admin_count bigint;
  target_role text;
begin
  if (select auth.uid()) is null or not public.is_admin() then
    raise exception 'Only administrators can change roles' using errcode = '42501';
  end if;
  if new_role not in ('admin', 'user') then
    raise exception 'Invalid role';
  end if;

  perform pg_advisory_xact_lock(714202613);
  select role into target_role from public.profiles where id = target_user_id for update;
  if target_role is null then
    raise exception 'User not found';
  end if;

  if target_role = 'admin' and new_role = 'user' then
    select count(*) into admin_count from public.profiles where role = 'admin';
    if admin_count <= 1 then
      raise exception 'The last administrator cannot be demoted';
    end if;
  end if;

  update public.profiles set role = new_role where id = target_user_id;
end;
$$;

revoke all on function public.set_profile_role(uuid, text) from public, anon;
grant execute on function public.set_profile_role(uuid, text) to authenticated;

alter table public.profiles enable row level security;
alter table public.categories enable row level security;
alter table public.mods enable row level security;

grant usage on schema public to anon, authenticated;
grant select on public.categories, public.mods to anon, authenticated;
grant insert, update, delete on public.categories, public.mods to authenticated;
grant select on public.profiles to authenticated;

drop policy if exists "profiles_read_self_or_admin" on public.profiles;
create policy "profiles_read_self_or_admin" on public.profiles
for select to authenticated
using (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "profiles_update_own_name" on public.profiles;
create policy "profiles_update_own_name" on public.profiles
for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

-- Users may edit their own display name only; role/email are not client-writable.
revoke update on public.profiles from anon, authenticated;
grant update (full_name) on public.profiles to authenticated;

drop policy if exists "categories_public_read" on public.categories;
create policy "categories_public_read" on public.categories
for select to anon, authenticated using (true);

drop policy if exists "categories_admin_insert" on public.categories;
create policy "categories_admin_insert" on public.categories
for insert to authenticated with check ((select public.is_admin()));

drop policy if exists "categories_admin_update" on public.categories;
create policy "categories_admin_update" on public.categories
for update to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists "categories_admin_delete" on public.categories;
create policy "categories_admin_delete" on public.categories
for delete to authenticated using ((select public.is_admin()));

drop policy if exists "mods_public_read_published" on public.mods;
create policy "mods_public_read_published" on public.mods
for select to anon, authenticated
using (status in ('approved', 'not_installable') or (select public.is_admin()));

drop policy if exists "mods_admin_insert" on public.mods;
create policy "mods_admin_insert" on public.mods
for insert to authenticated with check ((select public.is_admin()));

drop policy if exists "mods_admin_update" on public.mods;
create policy "mods_admin_update" on public.mods
for update to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists "mods_admin_delete" on public.mods;
create policy "mods_admin_delete" on public.mods
for delete to authenticated using ((select public.is_admin()));

-- Increment atomically, then return the private Storage object path.
-- A trusted Edge Function uses the result to mint a short-lived signed URL.
create or replace function public.register_mod_download(target_mod_id uuid)
returns table (archive_path text, file_name text, downloads bigint)
language plpgsql
security definer
set search_path = ''
as $$
declare
  affected_rows integer;
begin
  if (select auth.uid()) is null then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;

  return query
  update public.mods m
  set downloads = m.downloads + 1
  where m.id = target_mod_id
    and m.status = 'approved'
    and m.archive_path is not null
  returning m.archive_path, coalesce(m.file_name, 'download.zip'), m.downloads;

  get diagnostics affected_rows = row_count;
  if affected_rows = 0 then
    raise exception 'This mod is not downloadable';
  end if;
end;
$$;

revoke all on function public.register_mod_download(uuid) from public, anon;
grant execute on function public.register_mod_download(uuid) to authenticated;

-- Buckets: images public, ZIP archives private.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('mod-images', 'mod-images', true, 5242880, array['image/jpeg','image/png','image/webp','image/avif']),
  ('mod-archives', 'mod-archives', false, 52428800, array['application/zip','application/x-zip-compressed'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "mod_images_public_read" on storage.objects;
create policy "mod_images_public_read" on storage.objects
for select to anon, authenticated
using (bucket_id = 'mod-images');

drop policy if exists "mod_images_admin_insert" on storage.objects;
create policy "mod_images_admin_insert" on storage.objects
for insert to authenticated
with check (bucket_id = 'mod-images' and (select public.is_admin()));

drop policy if exists "mod_images_admin_update" on storage.objects;
create policy "mod_images_admin_update" on storage.objects
for update to authenticated
using (bucket_id = 'mod-images' and (select public.is_admin()))
with check (bucket_id = 'mod-images' and (select public.is_admin()));

drop policy if exists "mod_images_admin_delete" on storage.objects;
create policy "mod_images_admin_delete" on storage.objects
for delete to authenticated
using (bucket_id = 'mod-images' and (select public.is_admin()));

-- Do not grant direct Storage SELECT access to authenticated clients: that would
-- let users fetch archive objects without calling register_mod_download(),
-- bypassing the atomic download counter. A trusted Edge Function must verify
-- the user's JWT, call register_mod_download(), then mint a short-lived URL
-- with its server-side service-role client. Signed URLs work without this policy.
drop policy if exists "mod_archives_approved_read" on storage.objects;

drop policy if exists "mod_archives_admin_insert" on storage.objects;
create policy "mod_archives_admin_insert" on storage.objects
for insert to authenticated
with check (bucket_id = 'mod-archives' and (select public.is_admin()));

drop policy if exists "mod_archives_admin_update" on storage.objects;
create policy "mod_archives_admin_update" on storage.objects
for update to authenticated
using (bucket_id = 'mod-archives' and (select public.is_admin()))
with check (bucket_id = 'mod-archives' and (select public.is_admin()));

drop policy if exists "mod_archives_admin_delete" on storage.objects;
create policy "mod_archives_admin_delete" on storage.objects
for delete to authenticated
using (bucket_id = 'mod-archives' and (select public.is_admin()));

insert into public.categories (name, slug, description, sort_order)
values
  ('Circuits', 'circuits', 'Tracks, layouts and track-side scenery', 1),
  ('Karts', 'karts', 'Kart models, skins and liveries', 2),
  ('Engines', 'engines', 'Engines, gearboxes and performance parts', 3),
  ('Dashes', 'dashes', 'Dashboards, HUDs and telemetry displays', 4),
  ('Suits', 'suits', 'Driver suits and racing apparel', 5),
  ('Helmets', 'helmets', 'Helmet models', 6),
  ('Helmet paints', 'helmet-paints', 'Helmet paint schemes and designs', 7)
on conflict (slug) do nothing;