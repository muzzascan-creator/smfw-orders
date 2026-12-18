-- 045: Promo picture. An Admin uploads a picture under Administration › Promo Picture; customers see it full screen
-- when they open the app (once a day), with a "Continue to order" button that takes them to a new order.
-- Each promo has who sees it (All, Organic, Conventional, or customers ticked Promo), a first and last day, and an
-- On/Off switch. Pictures are kept in the public Storage bucket "promos" (anyone with the link can view a picture;
-- only Admins can add, change or remove them). Run once in Supabase: SQL Editor > New query > paste > Run.
-- Safe to run more than once. Needs 037 (customers.promo) for the "Promo customers" choice.

create table if not exists public.promo_pictures (
  id uuid primary key default gen_random_uuid(),
  image_path text not null,
  headline text,
  message text,
  audience text not null default 'all' check (audience in ('all', 'Organic', 'Conventional', 'promo')),
  starts_on date not null default current_date,
  ends_on date not null default current_date + 7,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_on >= starts_on)
);
alter table public.promo_pictures enable row level security;
drop policy if exists staff_read on public.promo_pictures;
create policy staff_read on public.promo_pictures for select using (public.is_admin() or public.is_manager());
drop policy if exists admin_write on public.promo_pictures;
create policy admin_write on public.promo_pictures for all using (public.is_admin()) with check (public.is_admin());
-- Signed-in logins see only promos that are On and running today (Sydney); the app picks the one for their customers.
drop policy if exists running_read on public.promo_pictures;
create policy running_read on public.promo_pictures for select to authenticated
  using (active and (now() at time zone 'Australia/Sydney')::date between starts_on and ends_on);
grant select, insert, update, delete on public.promo_pictures to authenticated;

-- Storage for the pictures: public to view, Admin only to change.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('promos', 'promos', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
drop policy if exists promos_admin_select on storage.objects;
create policy promos_admin_select on storage.objects for select to authenticated using (bucket_id = 'promos' and public.is_admin());
drop policy if exists promos_admin_insert on storage.objects;
create policy promos_admin_insert on storage.objects for insert to authenticated with check (bucket_id = 'promos' and public.is_admin());
drop policy if exists promos_admin_update on storage.objects;
create policy promos_admin_update on storage.objects for update to authenticated using (bucket_id = 'promos' and public.is_admin());
drop policy if exists promos_admin_delete on storage.objects;
create policy promos_admin_delete on storage.objects for delete to authenticated using (bucket_id = 'promos' and public.is_admin());

notify pgrst, 'reload schema';
select 'OK: promo pictures ready' as result;
