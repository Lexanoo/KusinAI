-- Only verified accounts reach cooks' data.
--
-- Anyone can type a made-up address when registering with email + password. Firebase marks the
-- account email_verified only after its owner opens the link in the verification email (Google
-- accounts are verified by Google). The app already holds unverified accounts at "Verify your
-- email"; this makes the database refuse them too, so a modified app can't get around it.
--
-- Every policy (profiles, settings, saved recipes, cooked dishes, sessions, photos, AI recipes,
-- admins) goes through public.firebase_uid(), so redefining it covers them all.

create or replace function public.firebase_uid()
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when auth.jwt() ->> 'iss' = 'https://securetoken.google.com/kusinai-b7c14'
     and auth.jwt() ->> 'aud' = 'kusinai-b7c14'
     and coalesce((auth.jwt() ->> 'email_verified')::boolean, false)
    then auth.jwt() ->> 'sub'
  end
$$;
