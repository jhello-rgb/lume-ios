-- Lume 1.8 - albums partages prives.
-- A executer dans un projet Supabase avant d'activer le partage dans l'APK.

create table if not exists public.lume_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Membre Lume'
    check (char_length(display_name) between 1 and 48),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.lume_shared_albums (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) between 1 and 80),
  description text not null default '' check (char_length(description) <= 500),
  cover_media_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.lume_shared_album_members (
  album_id uuid not null references public.lume_shared_albums(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'editor', 'viewer')),
  joined_at timestamptz not null default now(),
  primary key (album_id, user_id)
);

create table if not exists public.lume_shared_media (
  id uuid primary key default gen_random_uuid(),
  album_id uuid not null references public.lume_shared_albums(id) on delete cascade,
  uploader_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null check (media_type in ('image', 'video')),
  original_name text not null check (
    char_length(original_name) between 1 and 240
    and position('/' in original_name) = 0
    and position(chr(92) in original_name) = 0
    and original_name !~ '[[:cntrl:]]'
  ),
  mime_type text not null check (
    (media_type = 'image' and mime_type in (
      'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'
    ))
    or
    (media_type = 'video' and mime_type in (
      'video/mp4', 'video/quicktime', 'video/webm'
    ))
  ),
  storage_path text not null unique,
  preview_path text,
  width integer not null default 0 check (width >= 0),
  height integer not null default 0 check (height >= 0),
  duration_ms bigint check (duration_ms is null or duration_ms >= 0),
  taken_at timestamptz,
  checksum_sha256 text check (
    checksum_sha256 is null or checksum_sha256 ~ '^[0-9a-f]{64}$'
  ),
  byte_size bigint not null check (byte_size between 1 and 536870912),
  preview_mime_type text check (
    preview_mime_type is null
    or preview_mime_type in ('image/jpeg', 'image/png', 'image/webp')
  ),
  preview_byte_size bigint check (
    preview_byte_size is null
    or preview_byte_size between 1 and 33554432
  ),
  upload_state text not null default 'pending'
    check (upload_state in ('pending', 'ready')),
  created_at timestamptz not null default now(),
  check (
    (preview_path is null
      and preview_mime_type is null
      and preview_byte_size is null)
    or
    (preview_path is not null
      and preview_mime_type is not null
      and preview_byte_size is not null)
  ),
  check (
    (mime_type = 'image/jpeg' and lower(original_name) ~ '\.(jpg|jpeg)$')
    or (mime_type = 'image/png' and lower(original_name) ~ '\.png$')
    or (mime_type = 'image/webp' and lower(original_name) ~ '\.webp$')
    or (mime_type = 'image/heic' and lower(original_name) ~ '\.heic$')
    or (mime_type = 'image/heif' and lower(original_name) ~ '\.heif$')
    or (mime_type = 'video/mp4' and lower(original_name) ~ '\.mp4$')
    or (mime_type = 'video/quicktime' and lower(original_name) ~ '\.(mov|qt)$')
    or (mime_type = 'video/webm' and lower(original_name) ~ '\.webm$')
  ),
  check (
    width > 0
    and height > 0
    and (
      (media_type = 'image' and duration_ms is null)
      or (media_type = 'video' and duration_ms is not null and duration_ms > 0)
    )
  )
);

alter table public.lume_shared_albums
  drop constraint if exists lume_shared_albums_cover_media_id_fkey;
alter table public.lume_shared_albums
  add constraint lume_shared_albums_cover_media_id_fkey
  foreign key (cover_media_id) references public.lume_shared_media(id)
  on delete set null deferrable initially deferred;

create table if not exists public.lume_shared_album_invites (
  id uuid primary key default gen_random_uuid(),
  album_id uuid not null references public.lume_shared_albums(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete cascade,
  token_hash bytea not null unique,
  invited_role text not null default 'editor'
    check (invited_role in ('editor', 'viewer')),
  max_uses integer not null default 20 check (max_uses between 1 and 100),
  use_count integer not null default 0 check (
    use_count >= 0 and use_count <= max_uses
  ),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create index if not exists lume_shared_members_user_idx
  on public.lume_shared_album_members(user_id, joined_at desc);
create index if not exists lume_shared_media_album_idx
  on public.lume_shared_media(album_id, taken_at desc nulls last, created_at desc);
create index if not exists lume_shared_media_ready_album_idx
  on public.lume_shared_media(album_id, taken_at desc nulls last, created_at desc)
  where upload_state = 'ready';
create unique index if not exists lume_shared_media_preview_path_idx
  on public.lume_shared_media(preview_path)
  where preview_path is not null;
create index if not exists lume_shared_invites_album_idx
  on public.lume_shared_album_invites(album_id, expires_at desc);

create or replace function public.lume_touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists lume_profiles_touch on public.lume_profiles;
create trigger lume_profiles_touch
before update on public.lume_profiles
for each row execute function public.lume_touch_updated_at();

drop trigger if exists lume_albums_touch on public.lume_shared_albums;
create trigger lume_albums_touch
before update on public.lume_shared_albums
for each row execute function public.lume_touch_updated_at();

create or replace function public.lume_create_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.lume_profiles(id, display_name)
  values (
    new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), 'Membre Lume'), 48)
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists lume_auth_user_created on auth.users;
create trigger lume_auth_user_created
after insert on auth.users
for each row execute function public.lume_create_profile();

create or replace function public.lume_is_album_member(p_album_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.lume_shared_album_members membership
    where membership.album_id = p_album_id
      and membership.user_id = auth.uid()
  );
$$;

create or replace function public.lume_can_edit_album(p_album_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.lume_shared_album_members membership
    where membership.album_id = p_album_id
      and membership.user_id = auth.uid()
      and membership.role in ('owner', 'editor')
  );
$$;

create or replace function public.lume_owns_album(p_album_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.lume_shared_albums album
    where album.id = p_album_id and album.owner_id = auth.uid()
  );
$$;

create or replace function public.lume_shares_album_with(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user_id = auth.uid() or exists (
    select 1
    from public.lume_shared_album_members mine
    join public.lume_shared_album_members theirs
      on theirs.album_id = mine.album_id
    where mine.user_id = auth.uid() and theirs.user_id = p_user_id
  );
$$;

create or replace function public.lume_add_album_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.lume_shared_album_members(album_id, user_id, role)
  values (new.id, new.owner_id, 'owner')
  on conflict (album_id, user_id) do update set role = 'owner';
  return new;
end;
$$;

drop trigger if exists lume_album_owner_created on public.lume_shared_albums;
create trigger lume_album_owner_created
after insert on public.lume_shared_albums
for each row execute function public.lume_add_album_owner();

create or replace function public.lume_protect_album_integrity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.owner_id <> old.owner_id then
    raise exception 'Le proprietaire ne peut pas etre modifie directement';
  end if;
  if new.cover_media_id is not null and not exists (
    select 1 from public.lume_shared_media media
    where media.id = new.cover_media_id
      and media.album_id = new.id
      and media.upload_state = 'ready'
  ) then
    raise exception 'La couverture doit appartenir a cet album';
  end if;
  return new;
end;
$$;

drop trigger if exists lume_album_integrity on public.lume_shared_albums;
create trigger lume_album_integrity
before update on public.lume_shared_albums
for each row execute function public.lume_protect_album_integrity();

create or replace function public.lume_protect_media_integrity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.storage_path <> format(
    '%s/originals/%s', new.album_id::text, new.id::text
  ) then
    raise exception 'Chemin original invalide';
  end if;
  if new.preview_path is not null
     and new.preview_path <> format(
       '%s/previews/%s', new.album_id::text, new.id::text
     ) then
    raise exception 'Chemin apercu invalide';
  end if;
  if new.preview_path = new.storage_path then
    raise exception 'L apercu et l original doivent etre distincts';
  end if;

  -- Un editeur peut corriger la date et les dimensions, mais il ne doit jamais
  -- pouvoir detourner une ligne existante vers le fichier d'un autre membre.
  if tg_op = 'UPDATE' and (
    new.id is distinct from old.id
    or new.album_id is distinct from old.album_id
    or new.uploader_id is distinct from old.uploader_id
    or new.media_type is distinct from old.media_type
    or new.original_name is distinct from old.original_name
    or new.mime_type is distinct from old.mime_type
    or new.storage_path is distinct from old.storage_path
    or new.preview_path is distinct from old.preview_path
    or new.preview_mime_type is distinct from old.preview_mime_type
    or new.preview_byte_size is distinct from old.preview_byte_size
    or new.checksum_sha256 is distinct from old.checksum_sha256
    or new.byte_size is distinct from old.byte_size
    or new.created_at is distinct from old.created_at
  ) then
    raise exception 'Les informations du fichier sont immuables';
  end if;
  if tg_op = 'UPDATE'
     and new.upload_state is distinct from old.upload_state
     and not (
       old.upload_state = 'pending'
       and new.upload_state = 'ready'
       and old.uploader_id = auth.uid()
     ) then
    raise exception 'Transition d envoi invalide';
  end if;
  return new;
end;
$$;

drop trigger if exists lume_media_integrity on public.lume_shared_media;
create trigger lume_media_integrity
before insert or update on public.lume_shared_media
for each row execute function public.lume_protect_media_integrity();

create or replace function public.lume_create_album_invite(
  p_album_id uuid,
  p_role text default 'editor',
  p_valid_hours integer default 168,
  p_max_uses integer default 20
)
returns table(token text, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
  raw_token text;
  expiry timestamptz;
begin
  if not public.lume_owns_album(p_album_id) then
    raise exception 'Seul le proprietaire peut inviter des membres';
  end if;
  if p_role not in ('editor', 'viewer') then
    raise exception 'Role invalide';
  end if;
  if p_valid_hours < 1 or p_valid_hours > 720 then
    raise exception 'Duree invalide';
  end if;
  if p_max_uses < 1 or p_max_uses > 100 then
    raise exception 'Nombre d utilisations invalide';
  end if;

  raw_token := replace(gen_random_uuid()::text, '-', '')
    || left(replace(gen_random_uuid()::text, '-', ''), 16);
  expiry := now() + make_interval(hours => p_valid_hours);
  insert into public.lume_shared_album_invites(
    album_id, created_by, token_hash, invited_role, max_uses, expires_at
  ) values (
    p_album_id, auth.uid(), sha256(convert_to(raw_token, 'UTF8')),
    p_role, p_max_uses, expiry
  );
  return query select raw_token, expiry;
end;
$$;

create or replace function public.lume_join_shared_album(p_token text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  invitation public.lume_shared_album_invites%rowtype;
  inserted_count integer;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise';
  end if;
  if p_token is null or trim(p_token) !~ '^[0-9a-fA-F]{48}$' then
    raise exception 'Invitation invalide ou expiree';
  end if;
  select * into invitation
  from public.lume_shared_album_invites invite
  where invite.token_hash = sha256(convert_to(lower(trim(p_token)), 'UTF8'))
    and invite.expires_at > now()
    and invite.use_count < invite.max_uses
  for update;
  if invitation.id is null then
    raise exception 'Invitation invalide ou expiree';
  end if;

  insert into public.lume_shared_album_members(album_id, user_id, role)
  values (invitation.album_id, auth.uid(), invitation.invited_role)
  on conflict (album_id, user_id) do nothing;

  get diagnostics inserted_count = row_count;

  if inserted_count = 1 then
    update public.lume_shared_album_invites
    set use_count = use_count + 1
    where id = invitation.id;
  end if;
  return invitation.album_id;
end;
$$;

create or replace function public.lume_remove_album_member(
  p_album_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.lume_owns_album(p_album_id) then
    raise exception 'Seul le proprietaire peut retirer un membre';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Le proprietaire ne peut pas se retirer lui-meme';
  end if;
  delete from public.lume_shared_album_members
  where album_id = p_album_id and user_id = p_user_id;
end;
$$;

create or replace function public.lume_leave_shared_album(p_album_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.lume_owns_album(p_album_id) then
    raise exception 'Transferez ou supprimez l album avant de le quitter';
  end if;
  delete from public.lume_shared_album_members
  where album_id = p_album_id and user_id = auth.uid();
end;
$$;

alter table public.lume_profiles enable row level security;
alter table public.lume_shared_albums enable row level security;
alter table public.lume_shared_album_members enable row level security;
alter table public.lume_shared_media enable row level security;
alter table public.lume_shared_album_invites enable row level security;

drop policy if exists "lume profiles readable by members" on public.lume_profiles;
create policy "lume profiles readable by members"
on public.lume_profiles for select to authenticated
using (public.lume_shares_album_with(id));
drop policy if exists "lume profile editable by owner" on public.lume_profiles;
create policy "lume profile editable by owner"
on public.lume_profiles for update to authenticated
using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "lume albums readable by members" on public.lume_shared_albums;
create policy "lume albums readable by members"
on public.lume_shared_albums for select to authenticated
using (
  owner_id = auth.uid()
  or public.lume_is_album_member(id)
);
drop policy if exists "lume albums creatable by owner" on public.lume_shared_albums;
create policy "lume albums creatable by owner"
on public.lume_shared_albums for insert to authenticated
with check (owner_id = auth.uid());
drop policy if exists "lume albums editable by editors" on public.lume_shared_albums;
create policy "lume albums editable by editors"
on public.lume_shared_albums for update to authenticated
using (public.lume_can_edit_album(id))
with check (public.lume_can_edit_album(id));
drop policy if exists "lume albums deletable by owner" on public.lume_shared_albums;
create policy "lume albums deletable by owner"
on public.lume_shared_albums for delete to authenticated
using (public.lume_owns_album(id));

drop policy if exists "lume members readable by album members" on public.lume_shared_album_members;
create policy "lume members readable by album members"
on public.lume_shared_album_members for select to authenticated
using (public.lume_is_album_member(album_id));

drop policy if exists "lume media readable by album members" on public.lume_shared_media;
create policy "lume media readable by album members"
on public.lume_shared_media for select to authenticated
using (
  public.lume_is_album_member(album_id)
  and (upload_state = 'ready' or uploader_id = auth.uid())
);
drop policy if exists "lume media addable by editors" on public.lume_shared_media;
create policy "lume media addable by editors"
on public.lume_shared_media for insert to authenticated
with check (
  uploader_id = auth.uid()
  and upload_state = 'pending'
  and public.lume_can_edit_album(album_id)
);
drop policy if exists "lume media editable by editors" on public.lume_shared_media;
create policy "lume media editable by editors"
on public.lume_shared_media for update to authenticated
using (public.lume_can_edit_album(album_id))
with check (public.lume_can_edit_album(album_id));
drop policy if exists "lume media deletable by editors" on public.lume_shared_media;
create policy "lume media deletable by editors"
on public.lume_shared_media for delete to authenticated
using (public.lume_can_edit_album(album_id));

drop policy if exists "lume invites readable by owner" on public.lume_shared_album_invites;
create policy "lume invites readable by owner"
on public.lume_shared_album_invites for select to authenticated
using (public.lume_owns_album(album_id));
drop policy if exists "lume invites revocable by owner" on public.lume_shared_album_invites;
create policy "lume invites revocable by owner"
on public.lume_shared_album_invites for delete to authenticated
using (public.lume_owns_album(album_id));

-- Supabase peut appliquer des privileges par defaut aux nouvelles tables. On
-- repart donc explicitement de zero avant d'accorder le strict necessaire.
revoke all privileges on table public.lume_profiles from public, anon, authenticated;
revoke all privileges on table public.lume_shared_albums from public, anon, authenticated;
revoke all privileges on table public.lume_shared_album_members from public, anon, authenticated;
revoke all privileges on table public.lume_shared_media from public, anon, authenticated;
revoke all privileges on table public.lume_shared_album_invites from public, anon, authenticated;

grant select, update on public.lume_profiles to authenticated;
grant select, insert, update, delete on public.lume_shared_albums to authenticated;
grant select on public.lume_shared_album_members to authenticated;
grant select, insert, update, delete on public.lume_shared_media to authenticated;
grant select, delete on public.lume_shared_album_invites to authenticated;

grant all privileges on table public.lume_profiles to service_role;
grant all privileges on table public.lume_shared_albums to service_role;
grant all privileges on table public.lume_shared_album_members to service_role;
grant all privileges on table public.lume_shared_media to service_role;
grant all privileges on table public.lume_shared_album_invites to service_role;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'lume-shared',
  'lume-shared',
  false,
  536870912,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
        'video/mp4', 'video/quicktime', 'video/webm']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.lume_storage_album_id(p_name text)
returns uuid
language plpgsql
immutable
set search_path = ''
as $$
begin
  return split_part(p_name, '/', 1)::uuid;
exception when others then
  return null;
end;
$$;

-- Un objet n'est telechargeable que s'il correspond encore a une ligne media.
-- Cela rend immediatement inaccessible un ancien fichier reste dans Storage
-- apres une suppression ou un echec de nettoyage.
create or replace function public.lume_can_read_media_path(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.lume_shared_media media
    join public.lume_shared_album_members membership
      on membership.album_id = media.album_id
    where membership.user_id = auth.uid()
      and media.upload_state = 'ready'
      and (media.storage_path = p_name or media.preview_path = p_name)
  );
$$;

-- L'upload est reserve a une ligne creee au prealable. Un editeur ne peut donc
-- pas remplir le bucket avec des fichiers arbitraires sous l'identifiant album.
create or replace function public.lume_can_upload_media_path(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.lume_shared_media media
    join public.lume_shared_album_members membership
      on membership.album_id = media.album_id
    where membership.user_id = auth.uid()
      and membership.role in ('owner', 'editor')
      and media.uploader_id = auth.uid()
      and media.upload_state = 'pending'
      and (media.storage_path = p_name or media.preview_path = p_name)
  );
$$;

drop policy if exists "lume shared files readable by members" on storage.objects;
create policy "lume shared files readable by members"
on storage.objects for select to authenticated
using (
  bucket_id = 'lume-shared'
  and public.lume_can_read_media_path(name)
);
drop policy if exists "lume shared files addable by editors" on storage.objects;
create policy "lume shared files addable by editors"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'lume-shared'
  and owner_id = auth.uid()::text
  and public.lume_can_upload_media_path(name)
);
drop policy if exists "lume shared files editable by editors" on storage.objects;
-- Pas de policy UPDATE : les chemins sont immuables et l'upload utilise
-- x-upsert=false. Pour remplacer un fichier, il faut le supprimer puis le
-- recreer explicitement, ce qui evite d'ecraser l'original d'un autre membre.
drop policy if exists "lume shared files deletable by editors" on storage.objects;
create policy "lume shared files deletable by editors"
on storage.objects for delete to authenticated
using (
  bucket_id = 'lume-shared'
  and public.lume_can_edit_album(public.lume_storage_album_id(name))
);

-- Les fonctions SECURITY DEFINER ne doivent jamais rester executables via le
-- privilege PUBLIC implicite de PostgreSQL.
revoke all on function public.lume_touch_updated_at() from public, anon, authenticated;
revoke all on function public.lume_create_profile() from public, anon, authenticated;
revoke all on function public.lume_add_album_owner() from public, anon, authenticated;
revoke all on function public.lume_protect_album_integrity() from public, anon, authenticated;
revoke all on function public.lume_protect_media_integrity() from public, anon, authenticated;
revoke all on function public.lume_is_album_member(uuid) from public, anon, authenticated;
revoke all on function public.lume_can_edit_album(uuid) from public, anon, authenticated;
revoke all on function public.lume_owns_album(uuid) from public, anon, authenticated;
revoke all on function public.lume_shares_album_with(uuid) from public, anon, authenticated;
revoke all on function public.lume_storage_album_id(text) from public, anon, authenticated;
revoke all on function public.lume_can_read_media_path(text) from public, anon, authenticated;
revoke all on function public.lume_can_upload_media_path(text) from public, anon, authenticated;
revoke all on function public.lume_create_album_invite(uuid, text, integer, integer) from public, anon, authenticated;
revoke all on function public.lume_join_shared_album(text) from public, anon, authenticated;
revoke all on function public.lume_remove_album_member(uuid, uuid) from public, anon, authenticated;
revoke all on function public.lume_leave_shared_album(uuid) from public, anon, authenticated;

grant execute on function public.lume_is_album_member(uuid) to authenticated;
grant execute on function public.lume_can_edit_album(uuid) to authenticated;
grant execute on function public.lume_owns_album(uuid) to authenticated;
grant execute on function public.lume_shares_album_with(uuid) to authenticated;
grant execute on function public.lume_storage_album_id(text) to authenticated;
grant execute on function public.lume_can_read_media_path(text) to authenticated;
grant execute on function public.lume_can_upload_media_path(text) to authenticated;
grant execute on function public.lume_create_album_invite(uuid, text, integer, integer) to authenticated;
grant execute on function public.lume_join_shared_album(text) to authenticated;
grant execute on function public.lume_remove_album_member(uuid, uuid) to authenticated;
grant execute on function public.lume_leave_shared_album(uuid) to authenticated;
grant execute on function public.lume_create_album_invite(uuid, text, integer, integer) to service_role;
grant execute on function public.lume_join_shared_album(text) to service_role;
grant execute on function public.lume_remove_album_member(uuid, uuid) to service_role;
grant execute on function public.lume_leave_shared_album(uuid) to service_role;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'lume_shared_albums'
  ) then
    alter publication supabase_realtime add table public.lume_shared_albums;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'lume_shared_media'
  ) then
    alter publication supabase_realtime add table public.lume_shared_media;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'lume_shared_album_members'
  ) then
    alter publication supabase_realtime add table public.lume_shared_album_members;
  end if;
end;
$$;
