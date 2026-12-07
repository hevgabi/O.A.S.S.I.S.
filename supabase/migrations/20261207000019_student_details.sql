-- Migration 19: what a Student tells OASSIS about themself, and password resets
-- The details are in their own table because Admins can read profiles. Only the
-- Student and the server read them.

create table public.student_details (
  profile_id uuid         primary key
             references public.profiles (profile_id) on delete cascade,
  nickname   varchar(40)  check (length(btrim(nickname)) > 0),
  about_me   varchar(300) check (length(btrim(about_me)) > 0),
  photo_id   uuid         references public.knowledge_images (image_id) on delete set null,
  updated_at timestamptz  not null default now()
);

comment on table public.student_details is
  'Optional nickname, about-me text and photo of a Student. Read only by that Student and the server.';

create index student_details_photo_idx on public.student_details (photo_id)
  where photo_id is not null;

revoke all on table public.student_details from anon, authenticated;
grant select on table public.student_details to authenticated;
grant all on table public.student_details to service_role;
alter table public.student_details enable row level security;

create policy student_details_select_own on public.student_details
  for select to authenticated
  using (profile_id = public.current_student_profile_id());

-- Blank text clears a field. The photo is changed only by entry-image.
create function public.save_my_details(p_nickname text, p_about_me text)
returns public.student_details
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pid      uuid := public.current_student_profile_id();
  v_nickname text := nullif(btrim(regexp_replace(p_nickname, '\s+', ' ', 'g')), '');
  v_about    text := nullif(btrim(p_about_me), '');
  v_details  public.student_details;
begin
  if v_pid is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if length(v_nickname) > 40 or length(v_about) > 300 then
    raise exception 'invalid_input: nickname is up to 40 characters, about me up to 300'
      using errcode = '22023';
  end if;

  insert into public.student_details as d (profile_id, nickname, about_me)
  values (v_pid, v_nickname, v_about)
  on conflict (profile_id) do update
    set nickname = excluded.nickname, about_me = excluded.about_me, updated_at = now()
  returning d.* into v_details;
  return v_details;
end;
$$;

revoke all on function public.save_my_details(text, text) from public, anon, authenticated;
grant execute on function public.save_my_details(text, text) to authenticated, service_role;

-- ---------- Private images ----------
-- entry-image never shows a private image by its id. It counts toward the 9 GB.
alter table public.knowledge_images
  add column is_private boolean not null default false;

drop function public.reserve_image(uuid, uuid, integer);
create function public.reserve_image(
  p_image_id uuid,
  p_profile_id uuid,
  p_size_bytes integer,
  p_private boolean default false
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
  insert into public.knowledge_images
    (image_id, size_bytes, uploaded_by_profile_id, is_private)
  values (p_image_id, p_size_bytes, p_profile_id, p_private);
  return true;
end;
$$;

create or replace function public.unused_images()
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
    and not exists (select 1 from public.student_details d where d.photo_id = i.image_id)
  order by i.created_at
  limit 20
$$;

revoke all on function public.reserve_image(uuid, uuid, integer, boolean)
  from public, anon, authenticated;
grant execute on function public.reserve_image(uuid, uuid, integer, boolean) to service_role;

-- ---------- Password reset with a new code ----------
-- p_reset = true issues a code for an ACTIVE Student who forgot the password. The
-- old password keeps working until the Student uses the code (valid one day).
drop function public.admin_issue_activation_code(text);
create function public.admin_issue_activation_code(
  p_email text,
  p_reset boolean default false
)
returns table (email text, code text, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email    text := lower(btrim(coalesce(p_email, '')));
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';  -- 32, no 0/O/1/I
  v_bytes    bytea := extensions.gen_random_bytes(8);
  v_code     text := '';
  v_profile  public.profiles;
  v_expires  timestamptz := now()
    + case when p_reset then interval '1 day' else interval '7 days' end;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_input: enter a valid email' using errcode = '22023';
  end if;

  select * into v_profile from public.profiles p where p.email = v_email;
  if p_reset then
    if not found or v_profile.role <> 'student'
       or v_profile.account_status <> 'active' then
      raise exception 'invalid_input: only an active Student can get a reset code'
        using errcode = '22023';
    end if;
  elsif not found then
    insert into public.profiles (email, role, account_status)
    values (v_email, 'student', 'provisioned')
    returning * into v_profile;
  elsif v_profile.role <> 'student' or v_profile.account_status <> 'provisioned' then
    raise exception 'invalid_input: this account is already active or is not a Student'
      using errcode = '22023';
  end if;

  for i in 0..7 loop
    v_code := v_code || substr(v_alphabet, get_byte(v_bytes, i) % 32 + 1, 1);
  end loop;

  insert into public.activation_codes as a
    (profile_id, code_hash, expires_at, issued_by_profile_id)
  values (v_profile.profile_id,
          extensions.crypt(v_code, extensions.gen_salt('bf', 8)),
          v_expires, public.current_profile_id())
  on conflict on constraint activation_codes_pkey do update
    set code_hash = excluded.code_hash,
        expires_at = excluded.expires_at,
        issued_by_profile_id = excluded.issued_by_profile_id,
        issued_at = now();

  return query
  select v_email, substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4), v_expires;
end;
$$;

revoke all on function public.admin_issue_activation_code(text, boolean)
  from public, anon, authenticated;
grant execute on function public.admin_issue_activation_code(text, boolean)
  to authenticated, service_role;

create or replace function public.activation_code_matches(p_email text, p_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    join public.activation_codes a on a.profile_id = p.profile_id
    where p.email = lower(btrim(coalesce(p_email, '')))
      and p.role = 'student'
      and p.account_status in ('provisioned', 'active')
      and a.expires_at > now()
      and a.code_hash = extensions.crypt(
        upper(replace(btrim(coalesce(p_code, '')), '-', '')), a.code_hash)
  )
$$;

create or replace function public.complete_activation(p_email text)
returns public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_profile public.profiles;
begin
  update public.profiles p
  set account_status = 'active', activated_at = coalesce(p.activated_at, now())
  where p.email = lower(btrim(coalesce(p_email, '')))
    and p.role = 'student'
    and p.account_status in ('provisioned', 'active')
    and exists (
      select 1 from public.activation_codes a
      where a.profile_id = p.profile_id and a.expires_at > now()
    )
  returning * into v_profile;

  if not found then
    raise exception 'not_found: no pending activation for this email'
      using errcode = 'P0002';
  end if;

  delete from public.activation_codes a where a.profile_id = v_profile.profile_id;
  return v_profile;
end;
$$;
