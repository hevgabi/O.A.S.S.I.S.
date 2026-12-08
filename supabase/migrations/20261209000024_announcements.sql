-- Migration 24: announcements
-- An Admin posts them with a start and an end. Visitors and Students see only the
-- active ones, through get_active_announcements(), never the table.

create table public.announcements (
  announcement_id       uuid          primary key default gen_random_uuid(),
  created_by_profile_id uuid          not null default public.current_profile_id()
                        references public.profiles (profile_id) on delete restrict,
  title                 varchar(120)  not null check (length(btrim(title)) > 0),
  message               varchar(1000) not null check (length(btrim(message)) > 0),
  starts_at             timestamptz   not null,
  ends_at               timestamptz   not null,
  created_at            timestamptz   not null default now(),
  updated_at            timestamptz   not null default now(),
  constraint announcements_period_check check (ends_at > starts_at)
);

comment on table public.announcements is
  'Campus announcements. Active from starts_at (included) until ends_at (not included).';

create index announcements_ends_idx on public.announcements (ends_at);

create trigger announcements_touch
  before update on public.announcements
  for each row execute function public.touch_updated_at();

-- ---------- access: Admins only ----------
revoke all on table public.announcements from anon, authenticated;
grant select, delete on public.announcements to authenticated;
grant insert (title, message, starts_at, ends_at) on public.announcements to authenticated;
grant update (title, message, starts_at, ends_at) on public.announcements to authenticated;
grant all on table public.announcements to service_role;
alter table public.announcements enable row level security;

create policy announcements_admin_select on public.announcements
  for select to authenticated using (public.is_admin());
create policy announcements_admin_insert on public.announcements
  for insert to authenticated
  with check (public.is_admin() and created_by_profile_id = public.current_profile_id());
create policy announcements_admin_update on public.announcements
  for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
create policy announcements_admin_delete on public.announcements
  for delete to authenticated using (public.is_admin());

-- For everyone, signed in or not. Never returns who posted it.
create function public.get_active_announcements()
returns table (
  announcement_id uuid, title varchar, message varchar,
  starts_at timestamptz, ends_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select a.announcement_id, a.title, a.message, a.starts_at, a.ends_at
  from public.announcements a
  where a.starts_at <= now() and a.ends_at > now()
  order by a.starts_at desc, a.announcement_id
  limit 20
$$;

-- Uses the server time, so a wrong clock on the Admin's device does not matter.
create function public.admin_end_announcement(p_announcement_id uuid)
returns public.announcements
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.announcements;
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.announcements a
  set ends_at = now()
  where a.announcement_id = p_announcement_id
    and a.starts_at < now() and a.ends_at > now()
  returning a.* into v_row;
  if v_row.announcement_id is null then
    raise exception 'not_found: active announcement' using errcode = 'P0002';
  end if;
  return v_row;
end;
$$;

revoke all on function
  public.get_active_announcements(),
  public.admin_end_announcement(uuid)
from public, anon, authenticated;
grant execute on function public.get_active_announcements()
  to anon, authenticated, service_role;
grant execute on function public.admin_end_announcement(uuid)
  to authenticated, service_role;
