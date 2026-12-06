-- Migration 12: Student activation codes
-- An Admin enters a Student email; the Student profile is provisioned if new and
-- a one-time activation code is issued. Only a bcrypt hash of the code is
-- stored. The activate-student Edge Function checks the code, creates the Auth
-- account with the Student's own password, then completes the activation.

create table public.activation_codes (
  profile_id           uuid        primary key
                       references public.profiles (profile_id) on delete cascade,
  code_hash            text        not null,
  expires_at           timestamptz not null,
  issued_by_profile_id uuid        not null
                       references public.profiles (profile_id) on delete restrict,
  issued_at            timestamptz not null default now()
);

comment on table public.activation_codes is
  'One open activation code per provisioned Student. Hash only; server-side access.';

revoke all on table public.activation_codes from anon, authenticated;
grant all on table public.activation_codes to service_role;
alter table public.activation_codes enable row level security;

-- ---------- Admin: provision a Student and issue a code ----------
create function public.admin_issue_activation_code(p_email text)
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
  v_expires  timestamptz := now() + interval '7 days';
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_input: enter a valid email' using errcode = '22023';
  end if;

  select * into v_profile from public.profiles p where p.email = v_email;
  if not found then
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

create function public.admin_list_students()
returns table (
  profile_id uuid, email text, account_status varchar, activated_at timestamptz,
  created_at timestamptz, code_expires_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
  select p.profile_id, p.email, p.account_status, p.activated_at, p.created_at,
         a.expires_at
  from public.profiles p
  left join public.activation_codes a on a.profile_id = p.profile_id
  where p.role = 'student'
  order by p.account_status = 'provisioned' desc, p.email;
end;
$$;

-- ---------- Server-side only (activate-student Edge Function) ----------
-- ponytail: no per-email attempt limit; 32^8 codes with a 7-day expiry.
-- Add an attempts counter if guessing shows up in the logs.
create function public.activation_code_matches(p_email text, p_code text)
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
      and p.account_status = 'provisioned'
      and a.expires_at > now()
      and a.code_hash = extensions.crypt(
        upper(replace(btrim(coalesce(p_code, '')), '-', '')), a.code_hash)
  )
$$;

create function public.complete_activation(p_email text)
returns public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_profile public.profiles;
begin
  update public.profiles p
  set account_status = 'active', activated_at = now()
  where p.email = lower(btrim(coalesce(p_email, '')))
    and p.role = 'student'
    and p.account_status = 'provisioned'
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

revoke all on function
  public.admin_issue_activation_code(text),
  public.admin_list_students(),
  public.activation_code_matches(text, text),
  public.complete_activation(text)
from public, anon, authenticated;

grant execute on function
  public.admin_issue_activation_code(text),
  public.admin_list_students()
to authenticated, service_role;

grant execute on function
  public.activation_code_matches(text, text),
  public.complete_activation(text)
to service_role;

-- Activation now needs a code, so signing in no longer activates an account.
revoke execute on function public.activate_my_account() from authenticated;
