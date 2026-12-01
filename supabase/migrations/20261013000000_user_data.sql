-- KusinAI: every cook's data, kept per account so it follows them to any phone.
--
-- Sign-in stays on Firebase Authentication. Supabase is set up to trust Firebase ID tokens
-- (Dashboard → Authentication → Third-party auth → Firebase, project kusinai-b7c14), and every row
-- belongs to the Firebase user id (the token's "sub"). Row Level Security lets each cook read and
-- change only their own rows.

-- The signed-in cook's Firebase user id, or null for any other token (including the anon key).
create or replace function public.firebase_uid()
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when auth.jwt() ->> 'iss' = 'https://securetoken.google.com/kusinai-b7c14'
     and auth.jwt() ->> 'aud' = 'kusinai-b7c14'
    then auth.jwt() ->> 'sub'
  end
$$;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end
$$;

-- Who the cook is. photo_path points at their picture in the "avatars" storage bucket.
create table public.profiles (
  user_id      text primary key default public.firebase_uid(),
  email        text not null default '',
  display_name text,
  photo_path   text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- Profile → Preferences, plus the EN / FIL choice in the cooking assistant.
create table public.user_settings (
  user_id       text primary key default public.firebase_uid(),
  lang          text not null default 'en' check (lang in ('en', 'fil')),
  theme         text not null default 'system' check (theme in ('system', 'light', 'dark')),
  notifications boolean not null default true,
  weather       boolean not null default true,
  updated_at    timestamptz not null default now()
);

-- Hearted recipes (recipe ids from the app's built-in recipe list).
create table public.saved_recipes (
  user_id   text not null default public.firebase_uid(),
  recipe_id text not null,
  saved_at  timestamptz not null default now(),
  primary key (user_id, recipe_id)
);

-- Every dish finished in AI Cooking Mode; stats, streak, badges and level are worked out from it.
create table public.cooked_dishes (
  id        bigint generated always as identity primary key,
  user_id   text not null default public.firebase_uid(),
  recipe_id text not null,
  cooked_at timestamptz not null default now(),
  unique (user_id, recipe_id, cooked_at)
);
create index cooked_dishes_user_cooked_at on public.cooked_dishes (user_id, cooked_at);

-- The dish being cooked right now ("Continue cooking"), at most one per cook.
create table public.cooking_sessions (
  user_id     text primary key default public.firebase_uid(),
  recipe_id   text not null,
  step        int not null default 0,
  done        int[] not null default '{}',
  tip         int not null default 0,
  timer_end   timestamptz,
  timer_total int not null default 0,
  updated_at  timestamptz not null default now()
);

create trigger profiles_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();
create trigger user_settings_updated_at before update on public.user_settings
  for each row execute function public.set_updated_at();
create trigger cooking_sessions_updated_at before update on public.cooking_sessions
  for each row execute function public.set_updated_at();

-- Row Level Security: own rows only. Policies cover anon too, because a Firebase token without a
-- custom "role" claim reaches Postgres as anon; firebase_uid() is what actually checks the cook.
do $$
declare
  t text;
begin
  foreach t in array array['profiles', 'user_settings', 'saved_recipes', 'cooked_dishes', 'cooking_sessions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to anon, authenticated', t);
    execute format(
      'create policy "Cooks manage their own %1$s" on public.%1$I for all to anon, authenticated
         using (user_id = public.firebase_uid()) with check (user_id = public.firebase_uid())',
      t);
  end loop;
end
$$;

-- Profile photos: a private bucket, one folder per cook (<firebase uid>/avatar.png).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152, array['image/png'])
on conflict (id) do nothing;

create policy "Cooks read their own photo" on storage.objects for select to anon, authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = public.firebase_uid());
create policy "Cooks upload their own photo" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = public.firebase_uid());
create policy "Cooks replace their own photo" on storage.objects for update to anon, authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = public.firebase_uid())
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = public.firebase_uid());
create policy "Cooks delete their own photo" on storage.objects for delete to anon, authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = public.firebase_uid());
