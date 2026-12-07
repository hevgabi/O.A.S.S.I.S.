-- Migration 17: one optional image per knowledge entry, stored in Cloudflare R2.
-- The entry-image Edge Function is the only writer. Every stored object has a
-- row here, so the sum of size_bytes is the storage in use. reserve_image
-- refuses an upload that would pass 9 GB, under R2's 10 GB free tier.

create table public.knowledge_images (
  image_id               uuid        primary key,
  size_bytes             integer     not null check (size_bytes between 1 and 1048576),
  uploaded_by_profile_id uuid        not null
                         references public.profiles (profile_id) on delete restrict,
  created_at             timestamptz not null default now()
);

comment on table public.knowledge_images is
  'Images in the R2 bucket, keyed by image_id. Server-side only.';

revoke all on table public.knowledge_images from anon, authenticated;
grant all on table public.knowledge_images to service_role;
alter table public.knowledge_images enable row level security;

alter table public.knowledge_entries
  add column image_id uuid references public.knowledge_images (image_id) on delete set null;
alter table public.messages
  add column image_id uuid references public.knowledge_images (image_id) on delete set null;

create index knowledge_entries_image_idx on public.knowledge_entries (image_id)
  where image_id is not null;
create index messages_image_idx on public.messages (image_id)
  where image_id is not null;

grant insert (image_id), update (image_id) on public.knowledge_entries to authenticated;

-- Claims storage BEFORE the upload. The lock makes parallel uploads take turns,
-- so together they cannot pass the limit. Returns false when storage is full.
create function public.reserve_image(
  p_image_id uuid,
  p_profile_id uuid,
  p_size_bytes integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform pg_advisory_xact_lock(hashtext('knowledge_images'));
  if (select coalesce(sum(i.size_bytes), 0) from public.knowledge_images i)
     + p_size_bytes > 9000000000 then
    return false;
  end if;
  insert into public.knowledge_images (image_id, size_bytes, uploaded_by_profile_id)
  values (p_image_id, p_size_bytes, p_profile_id);
  return true;
end;
$$;

-- Images no entry uses any more. The hour protects an image whose entry is
-- still being saved.
create function public.unused_images()
returns table (image_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select i.image_id
  from public.knowledge_images i
  where i.created_at < now() - interval '1 hour'
    and not exists (select 1 from public.knowledge_entries e where e.image_id = i.image_id)
  order by i.created_at
  limit 20
$$;

revoke all on function public.reserve_image(uuid, uuid, integer) from public, anon, authenticated;
revoke all on function public.unused_images() from public, anon, authenticated;
grant execute on function public.reserve_image(uuid, uuid, integer) to service_role;
grant execute on function public.unused_images() to service_role;
