-- KusinAI: recipes in the cloud, managed by admins, plus each cook's own AI recipes.
--
-- Status of a row in public.recipes:
--   official  published by an admin; everyone sees it (a new dish, or an edit of a built-in one)
--   hidden    a built-in recipe an admin removed (the row only carries the id)
--   private   an AI recipe a cook kept for themselves
--   pending   an AI recipe a cook sent to the admins for review
--
-- Who is an admin is decided here, on the server, never by the app: add their Firebase user id
-- (Firebase console → Authentication → Users → User UID) to public.admins in the SQL editor:
--   insert into public.admins (user_id, note) values ('<firebase uid>', 'Juan, thesis panel demo');

create table public.admins (
  user_id    text primary key,
  note       text,
  created_at timestamptz not null default now()
);

-- Is the signed-in cook an admin? (security definer: it may read admins, which cooks can't list)
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.admins where user_id = public.firebase_uid())
$$;

alter table public.admins enable row level security;
grant select on public.admins to anon, authenticated;
-- A cook can only see whether they themselves are an admin; nobody can change the list from the app
create policy "Cooks see their own admin row" on public.admins for select to anon, authenticated
  using (user_id = public.firebase_uid());

create table public.recipes (
  id         text primary key,
  owner_id   text not null default public.firebase_uid(),
  status     text not null check (status in ('official', 'hidden', 'private', 'pending')),
  data       jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index recipes_status on public.recipes (status);
create index recipes_owner on public.recipes (owner_id);

create trigger recipes_updated_at before update on public.recipes
  for each row execute function public.set_updated_at();

alter table public.recipes enable row level security;
grant select, insert, update, delete on public.recipes to anon, authenticated;

-- Everyone (signed in or not) reads the published list; cooks also read their own AI recipes;
-- admins read everything (including the review queue).
create policy "Read published, own, or everything as admin" on public.recipes for select to anon, authenticated
  using (status in ('official', 'hidden') or owner_id = public.firebase_uid() or public.is_admin());

-- Cooks may only save their own AI recipes as private or pending; only admins publish or hide.
create policy "Cooks add their own AI recipes, admins anything" on public.recipes for insert to anon, authenticated
  with check (
    public.is_admin()
    or (public.firebase_uid() is not null and owner_id = public.firebase_uid() and status in ('private', 'pending'))
  );

create policy "Cooks change their own AI recipes, admins anything" on public.recipes for update to anon, authenticated
  using (public.is_admin() or (owner_id = public.firebase_uid() and status in ('private', 'pending')))
  with check (public.is_admin() or (owner_id = public.firebase_uid() and status in ('private', 'pending')));

create policy "Cooks delete their own AI recipes, admins anything" on public.recipes for delete to anon, authenticated
  using (public.is_admin() or (owner_id = public.firebase_uid() and status in ('private', 'pending')));

-- Recipe photos: anyone can view them (they're on published recipes); only admins upload.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('recipe-photos', 'recipe-photos', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "Admins upload recipe photos" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'recipe-photos' and public.is_admin());
create policy "Admins replace recipe photos" on storage.objects for update to anon, authenticated
  using (bucket_id = 'recipe-photos' and public.is_admin())
  with check (bucket_id = 'recipe-photos' and public.is_admin());
create policy "Admins delete recipe photos" on storage.objects for delete to anon, authenticated
  using (bucket_id = 'recipe-photos' and public.is_admin());
