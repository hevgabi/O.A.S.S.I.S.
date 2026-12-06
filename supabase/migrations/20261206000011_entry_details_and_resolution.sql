-- Migration 11: knowledge entry details and inquiry resolution
-- knowledge_entries gains category, office, valid_until and who published it.
-- unanswered_inquiries can be marked resolved, optionally by an entry.
-- Expired entries (valid_until before today) are no longer retrievable.

alter table public.knowledge_entries
  add column category varchar(30) not null default 'general'
    check (category in ('enrollment', 'registrar', 'fees', 'schedules',
                        'offices', 'student_services', 'events', 'general')),
  add column office varchar(120)
    check (office is null or length(btrim(office)) > 0),
  add column valid_until date,
  add column approved_by_profile_id uuid
    references public.profiles (profile_id) on delete restrict,
  add column approved_at timestamptz;

-- Records the Admin who publishes an entry; clears it when unpublished.
create function public.stamp_entry_approval()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.publication_status = 'published' then
    if tg_op = 'INSERT' or old.publication_status <> 'published' then
      new.approved_by_profile_id := coalesce(
        public.current_profile_id(), new.created_by_profile_id);
      new.approved_at := now();
    else
      new.approved_by_profile_id := old.approved_by_profile_id;
      new.approved_at := old.approved_at;
    end if;
  else
    new.approved_by_profile_id := null;
    new.approved_at := null;
  end if;
  return new;
end;
$$;

create trigger knowledge_entries_stamp_approval
  before insert or update on public.knowledge_entries
  for each row execute function public.stamp_entry_approval();

grant insert (category, office, valid_until)
  on public.knowledge_entries to authenticated;
grant update (category, office, valid_until)
  on public.knowledge_entries to authenticated;

alter table public.unanswered_inquiries
  add column resolved_at timestamptz,
  add column resolved_entry_id uuid
    references public.knowledge_entries (entry_id) on delete set null;

-- ---------- retrieval: adds category/office, hides expired entries ----------
drop function public.get_published_knowledge(text, integer);

create function public.get_published_knowledge(
  p_search text default null,
  p_limit integer default 20
)
returns table (
  entry_id uuid, title varchar, content text, category varchar,
  office varchar, updated_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select e.entry_id, e.title, e.content, e.category, e.office, e.updated_at
  from public.knowledge_entries e
  where e.publication_status = 'published'
    and (e.valid_until is null or e.valid_until >= current_date)
    and (
      nullif(btrim(p_search), '') is null
      or position(lower(btrim(p_search)) in lower(e.title)) > 0
      or position(lower(btrim(p_search)) in lower(e.content)) > 0
    )
  order by e.updated_at desc, e.entry_id
  limit least(greatest(coalesce(p_limit, 20), 1), 100)
$$;

revoke all on function public.get_published_knowledge(text, integer)
  from public, anon, authenticated;
grant execute on function public.get_published_knowledge(text, integer)
  to anon, authenticated, service_role;

-- ---------- Admin: open inquiries only, and resolving them ----------
create or replace function public.admin_get_unanswered_inquiries(
  p_limit integer default 50,
  p_before_recorded_at timestamptz default null
)
returns table (
  inquiry_id uuid, inquiry_text text, recorded_at timestamptz,
  source text, student_email text, message_id uuid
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
  select u.inquiry_id, u.inquiry_text, u.recorded_at,
         case when u.message_id is null then 'visitor' else 'student' end,
         p.email::text, u.message_id
  from public.unanswered_inquiries u
  left join public.messages m on m.message_id = u.message_id
  left join public.conversations c on c.conversation_id = m.conversation_id
  left join public.profiles p on p.profile_id = c.student_profile_id
  where u.resolved_at is null
    and (p_before_recorded_at is null or u.recorded_at < p_before_recorded_at)
  order by u.recorded_at desc, u.inquiry_id desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;

create function public.admin_resolve_inquiry(
  p_inquiry_id uuid,
  p_entry_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_entry_id is not null and not exists (
    select 1 from public.knowledge_entries where entry_id = p_entry_id
  ) then
    raise exception 'not_found: knowledge entry' using errcode = 'P0002';
  end if;

  update public.unanswered_inquiries
  set resolved_at = now(), resolved_entry_id = p_entry_id
  where inquiry_id = p_inquiry_id and resolved_at is null;
  if not found then
    raise exception 'not_found: open inquiry' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.admin_resolve_inquiry(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.admin_resolve_inquiry(uuid, uuid)
  to authenticated, service_role;
