-- KusinAI: admins can read recipe photos through the API too. Storage reads back every file it writes
-- (and upserts look for an existing one first), so uploads to recipe-photos failed RLS without this.
-- Cooks don't need it: the bucket is public, and the app shows photos by their public URL.

create policy "Admins read recipe photos" on storage.objects for select to anon, authenticated
  using (bucket_id = 'recipe-photos' and public.is_admin());
